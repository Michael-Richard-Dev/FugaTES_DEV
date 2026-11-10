using System.Diagnostics;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text.Json;
using FugaTES.Aplicacao.Configuracao;

namespace FugaTES.WinForms.ManualRetry;

public sealed record LocalRetryCommandTunnelOptions
{
    public bool Enabled{get;init;}
    public string Host{get;init;}="";
    public string User{get;init;}="";
    public string IdentityFile{get;init;}="";
    public string KnownHostsFile{get;init;}="";
    /// <summary>
    /// A PORTA REMOTA DO SERVICO DE COMANDOS. O padrao e a do DEV110, que e o unico perfil escrito
    /// antes de existirem tres ambientes.
    ///
    /// Ela tem de ser uma porta de <see cref="ComandoRetryIngressos"/>: antes de 10/11/2026 a
    /// guarda exigia literalmente 18763, o que tornava QUALQUER outro ambiente impossivel de
    /// atender - e e por isso que o botao "Reenviar" do QAS120 nunca teve para onde falar.
    /// </summary>
    public int RemoteCommandPort{get;init;}=ComandoRetryIngressos.Dev110.Porta;

    /// <summary>
    /// A PONTA LOCAL DO "-L" E A MESMA PORTA, e isso nao e simetria gratuita.
    ///
    /// O local era 127.0.0.1:18763 FIXO. Dois desktops na mesma maquina Windows - o do DEV110 e o
    /// do QAS120 - disputariam essa porta: o segundo tunel falharia, ou o cliente de um ambiente
    /// falaria pelo tunel do outro, que e pior porque funciona.
    /// </summary>
    public int LocalCommandPort => RemoteCommandPort;
}

public sealed record LocalRetryCommandTunnelListener(int ProcessId,string ExecutablePath,string CommandLine);

// Dedicated local ACM command transport. No remote command or SSH configuration change.
public sealed class LocalRetryCommandTunnel(LocalRetryCommandTunnelOptions options,Func<CancellationToken,Task<LocalRetryCommandTunnelListener?>>? listenerProbe=null):IDisposable
{
    readonly SemaphoreSlim gate=new(1,1);
    readonly CancellationTokenSource closed=new();
    Process? verified;
    bool owned;
    volatile bool disposed;
    DateTimeOffset nextStart;
    public static string SshExecutable=>Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
    public static string[] BuildArguments(LocalRetryCommandTunnelOptions o)
    {
        // A PORTA PASSOU A SER CONFERIDA CONTRA A TABELA, e nao contra o literal 18763. A guarda
        // nao afrouxou: porta fora da tabela continua recusada, e e a tabela que diz quais sao -
        // o que mudou e deixar de existir UM ambiente possivel.
        if(!o.Enabled || o.Host!="192.168.17.40" || o.User!="michael" ||
            !Array.Exists(ComandoRetryIngressos.Aprovados,i=>i.Porta==o.RemoteCommandPort) ||
            !Path.IsPathFullyQualified(o.IdentityFile) || !Path.IsPathFullyQualified(o.KnownHostsFile) ||
            o.IdentityFile.Any(char.IsControl) || o.KnownHostsFile.Any(char.IsControl))
            throw new InvalidOperationException("SSH_BINDING_REQUIRED");
        return ["-N","-T","-a","-x","-F","NUL","-i",o.IdentityFile,
            "-o","PermitLocalCommand=no",
            "-o","BatchMode=yes","-o","IdentitiesOnly=yes","-o","IdentityAgent=none",
            "-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","UserKnownHostsFile="+o.KnownHostsFile,
            "-o","GlobalKnownHostsFile=NUL","-o","ConnectTimeout=10","-o","ControlMaster=no","-o","ControlPath=none",
            "-o","ProxyCommand=none","-o","ProxyJump=none","-o","ExitOnForwardFailure=yes",
            "-o","ServerAliveInterval=30","-o","ServerAliveCountMax=3",
            "-L","127.0.0.1:"+o.LocalCommandPort.ToString(System.Globalization.CultureInfo.InvariantCulture)+":127.0.0.1:"+o.RemoteCommandPort.ToString(System.Globalization.CultureInfo.InvariantCulture),o.User+"@"+o.Host];
    }
    public static bool IsApprovedCommand(string executable,IReadOnlyList<string> arguments,LocalRetryCommandTunnelOptions o)
        =>string.Equals(executable,SshExecutable,StringComparison.OrdinalIgnoreCase) &&
            arguments.SequenceEqual(BuildArguments(o),StringComparer.Ordinal);

    // Teardown may synchronously wait for this gate on the UI thread. No awaited operation below may capture it.
    public async Task EnsureAsync(CancellationToken ct)
    {
        using var linked=CancellationTokenSource.CreateLinkedTokenSource(ct,closed.Token);
        ct=linked.Token;
        await gate.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            ObjectDisposedException.ThrowIf(disposed,this);
            var args=BuildArguments(options);
            if(verified is {HasExited:false})
            {
                var active=await ProbeListenerAsync(ct).ConfigureAwait(false);
                if(active?.ProcessId!=verified.Id || !IsApprovedCommand(active.ExecutablePath,SplitCommand(active.CommandLine).Skip(1).ToArray(),options))
                    throw new InvalidOperationException("LOCAL_PORT_UNTRUSTED");
                return;
            }
            ReleaseVerified();
            var peer=await ProbeListenerAsync(ct).ConfigureAwait(false);
            if(peer is not null)
            {
                var command=SplitCommand(peer.CommandLine);
                if(command.Length<2 || !IsApprovedCommand(peer.ExecutablePath,command.Skip(1).ToArray(),options))
                    throw new InvalidOperationException("LOCAL_PORT_UNTRUSTED");
                verified=Process.GetProcessById(peer.ProcessId);
                if(verified.HasExited)throw new InvalidOperationException("SSH_CONNECT_FAILED");
                return; // Reuse verified existing tunnel; it remains externally owned.
            }
            if(DateTimeOffset.UtcNow<nextStart)throw new InvalidOperationException("SSH_CONNECT_FAILED");
            nextStart=DateTimeOffset.UtcNow.AddSeconds(20);
            if(!File.Exists(SshExecutable)||!File.Exists(options.IdentityFile)||!File.Exists(options.KnownHostsFile))
                throw new InvalidOperationException("SSH_PREREQUISITE_MISSING");
            var start=new ProcessStartInfo(SshExecutable){UseShellExecute=false,CreateNoWindow=true,
                RedirectStandardOutput=true,RedirectStandardError=true};
            foreach(var a in args)start.ArgumentList.Add(a);
            verified=Process.Start(start)??throw new InvalidOperationException("SSH_CONNECT_FAILED");owned=true;
            // Discard diagnostics: neither private data nor raw authentication messages reach logs/UI.
            _=verified.StandardError.ReadToEndAsync();_=verified.StandardOutput.ReadToEndAsync();
            var until=DateTimeOffset.UtcNow.AddSeconds(12);
            while(DateTimeOffset.UtcNow<until)
            {
                ct.ThrowIfCancellationRequested();
                if(verified.HasExited)throw new InvalidOperationException("SSH_CONNECT_FAILED");
                using var tcp=new TcpClient();
                try
                {
                    await tcp.ConnectAsync("127.0.0.1",options.LocalCommandPort,ct).ConfigureAwait(false);
                    var listener=await ProbeListenerAsync(ct).ConfigureAwait(false);
                    if(listener?.ProcessId!=verified.Id || !IsApprovedCommand(listener.ExecutablePath,SplitCommand(listener.CommandLine).Skip(1).ToArray(),options))
                        throw new InvalidOperationException("LOCAL_PORT_UNTRUSTED");
                    return;
                }
                catch(SocketException){await Task.Delay(200,ct).ConfigureAwait(false);}
            }
            throw new InvalidOperationException("SSH_CONNECT_FAILED");
        }
        catch
        {
            ReleaseVerified();throw;
        }
        finally{gate.Release();}
    }

    Task<LocalRetryCommandTunnelListener?> ProbeListenerAsync(CancellationToken ct)
        =>(listenerProbe??(c=>InspectListenerAsync(options.LocalCommandPort,c)))(ct);

    /// <remarks>
    /// A PORTA E PARAMETRO porque este metodo era estatico com o 18763 dentro do script: a prova
    /// de "quem escuta a ponta local" olhava SEMPRE a porta do DEV110, entao num desktop de QAS
    /// ela provaria o listener do ambiente errado - ou nenhum. Vem da tabela, e por ser um inteiro
    /// nao ha o que escapar no script.
    /// </remarks>
    static async Task<LocalRetryCommandTunnelListener?> InspectListenerAsync(int portaLocal,CancellationToken ct)
    {
        // Local metadata only, filtered to the dedicated loopback listener. No credential APIs or files.
        var script="$ErrorActionPreference='Stop'; $c=@(Get-NetTCPConnection -State Listen -LocalPort "
            +portaLocal.ToString(System.Globalization.CultureInfo.InvariantCulture)
            +" -ErrorAction SilentlyContinue); if($c.Count -eq 0){'null';exit}; if($c.Count -ne 1 -or $c[0].LocalAddress -ne '127.0.0.1'){throw 'UntrustedListener'}; $p=Get-CimInstance Win32_Process -Filter ('ProcessId='+$c[0].OwningProcess); if($null -eq $p){throw 'UnknownListener'}; @{ProcessId=$p.ProcessId;ExecutablePath=$p.ExecutablePath;CommandLine=$p.CommandLine}|ConvertTo-Json -Compress";
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"WindowsPowerShell","v1.0","powershell.exe"))
            {UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true};
        foreach(var arg in new[]{"-NoProfile","-NonInteractive","-Command",script})start.ArgumentList.Add(arg);
        using var process=Process.Start(start)??throw new InvalidOperationException("LOCAL_PORT_UNTRUSTED");
        using var limit=CancellationTokenSource.CreateLinkedTokenSource(ct);limit.CancelAfter(TimeSpan.FromSeconds(12));
        var output=process.StandardOutput.ReadToEndAsync(limit.Token);_=process.StandardError.ReadToEndAsync();
        try
        {
            await process.WaitForExitAsync(limit.Token).ConfigureAwait(false);
            if(process.ExitCode!=0)throw new InvalidOperationException("LOCAL_PORT_UNTRUSTED");
            return JsonSerializer.Deserialize<LocalRetryCommandTunnelListener>(await output.ConfigureAwait(false));
        }
        catch{if(!process.HasExited)process.Kill();throw;}
    }
    static string[] SplitCommand(string command)
    {
        if(string.IsNullOrWhiteSpace(command))return [];
        var pointer=CommandLineToArgvW(command,out var count);
        if(pointer==IntPtr.Zero)return [];
        try{return Enumerable.Range(0,count).Select(i=>Marshal.PtrToStringUni(Marshal.ReadIntPtr(pointer,i*IntPtr.Size))??"").ToArray();}
        finally{LocalFree(pointer);}
    }
    [DllImport("shell32.dll",SetLastError=true,CharSet=CharSet.Unicode)]
    static extern IntPtr CommandLineToArgvW(string command,out int count);
    [DllImport("kernel32.dll")]static extern IntPtr LocalFree(IntPtr memory);
    void ReleaseVerified()
    {
        var process=verified;var terminate=owned;verified=null;owned=false;
        if(process is null)return;
        try
        {
            if(terminate&&!process.HasExited)process.Kill();
        }
        catch(InvalidOperationException){} // The owned process may have exited between inspection and cleanup.
        finally{process.Dispose();}
    }
    public void Dispose()
    {
        closed.Cancel();
        gate.Wait();
        try
        {
            if(disposed)return;disposed=true;
            // Cancel preparation and serialize teardown with it; never terminate a reused external process.
            ReleaseVerified();
        }
        finally{gate.Release();}
    }
}




