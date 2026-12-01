using System.Diagnostics;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace FugaTES.WinForms.Monitor;

public sealed record LocalReadTunnelOptions
{
    public bool Enabled{get;init;}
    public string Host{get;init;}="";
    public string User{get;init;}="";
    public string IdentityFile{get;init;}="";
    public string KnownHostsFile{get;init;}="";
    public int RemoteReadPort{get;init;}=18761;
}

// Dedicated local GET transport. Never sends a remote command or changes SSH configuration.
public sealed class LocalReadTunnel(LocalReadTunnelOptions options):IDisposable
{
    readonly SemaphoreSlim gate=new(1,1);
    Process? verified;
    bool owned,disposed;
    DateTimeOffset nextStart;
    public static string SshExecutable=>Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
    public static string[] BuildArguments(LocalReadTunnelOptions o)
    {
        // A porta remota sai de LeituraPrivadaIngressos, que e a lista UNICA dos canais.
        //
        // Ate 06/11/2026 esta era uma das tres copias da mesma regra - receptor, tunel e sessao
        // unificada -, e eu converti duas achando que eram so essas. A terceira exigia 18762 e
        // recusou o QAS120 com "Binding SSH de leitura ausente ou invalido": mensagem que nao
        // aponta para porta nenhuma, num lugar que eu tinha certeza de ter coberto.
        if(!o.Enabled || o.Host!="192.168.17.40" || o.User!="michael" ||
            !FugaTES.Aplicacao.Configuracao.LeituraPrivadaIngressos.EhPortaRemotaAprovada(o.RemoteReadPort) ||
            !Path.IsPathFullyQualified(o.IdentityFile) || !Path.IsPathFullyQualified(o.KnownHostsFile) ||
            o.IdentityFile.Any(char.IsControl) || o.KnownHostsFile.Any(char.IsControl))
            throw new PhysicalConnectionException("SSH_BINDING_REQUIRED");
        return ["-N","-T","-F","NUL","-i",o.IdentityFile,
            "-o","BatchMode=yes","-o","IdentitiesOnly=yes","-o","IdentityAgent=none",
            "-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","UserKnownHostsFile="+o.KnownHostsFile,
            "-o","GlobalKnownHostsFile=NUL","-o","ConnectTimeout=10","-o","ControlMaster=no","-o","ControlPath=none",
            "-o","ProxyCommand=none","-o","ProxyJump=none","-o","ExitOnForwardFailure=yes",
            "-o","ServerAliveInterval=30","-o","ServerAliveCountMax=3",
            "-L","127.0.0.1:18761:127.0.0.1:"+o.RemoteReadPort,o.User+"@"+o.Host];
    }
    public static bool IsApprovedCommand(string executable,IReadOnlyList<string> arguments,LocalReadTunnelOptions o)
        =>string.Equals(executable,SshExecutable,StringComparison.OrdinalIgnoreCase) &&
            arguments.SequenceEqual(BuildArguments(o),StringComparer.OrdinalIgnoreCase);

    public async Task EnsureAsync(CancellationToken ct)
    {
        await gate.WaitAsync(ct);
        try
        {
            ObjectDisposedException.ThrowIf(disposed,this);
            var args=BuildArguments(options);
            if(verified is {HasExited:false})return;
            verified?.Dispose();verified=null;owned=false;
            // NINGUEM NA PORTA NAO PRECISA DE INSPECAO: nao ha processo para aprovar nem para
            // recusar. Perguntar pelo PID primeiro (45ms) evita o powershell de 3,3s no caso mais
            // comum, que e o desktop abrindo com a porta livre.
            var peer=await PidEscutandoAsync(ct) is null?null:await InspectListenerAsync(ct);
            if(peer is not null)
            {
                var command=SplitCommand(peer.CommandLine);
                if(command.Length<2 || !IsApprovedCommand(peer.ExecutablePath,command.Skip(1).ToArray(),options))
                    throw new PhysicalConnectionException("LOCAL_PORT_UNTRUSTED");
                verified=Process.GetProcessById(peer.ProcessId);
                if(verified.HasExited)throw new PhysicalConnectionException("SSH_CONNECT_FAILED");
                return; // Reuse verified existing tunnel; it remains externally owned.
            }
            if(DateTimeOffset.UtcNow<nextStart)throw new PhysicalConnectionException("SSH_CONNECT_FAILED");
            nextStart=DateTimeOffset.UtcNow.AddSeconds(20);
            if(!File.Exists(SshExecutable)||!File.Exists(options.IdentityFile)||!File.Exists(options.KnownHostsFile))
                throw new PhysicalConnectionException("SSH_PREREQUISITE_MISSING");
            var start=new ProcessStartInfo(SshExecutable){UseShellExecute=false,CreateNoWindow=true,
                RedirectStandardOutput=true,RedirectStandardError=true};
            foreach(var a in args)start.ArgumentList.Add(a);
            verified=Process.Start(start)??throw new PhysicalConnectionException("SSH_CONNECT_FAILED");owned=true;
            // Discard diagnostics: neither private data nor raw authentication messages reach logs/UI.
            _=verified.StandardError.ReadToEndAsync();_=verified.StandardOutput.ReadToEndAsync();
            var until=DateTimeOffset.UtcNow.AddSeconds(12);
            while(DateTimeOffset.UtcNow<until)
            {
                ct.ThrowIfCancellationRequested();
                if(verified.HasExited)throw new PhysicalConnectionException("SSH_CONNECT_FAILED");
                using var tcp=new TcpClient();
                try
                {
                    await tcp.ConnectAsync("127.0.0.1",18761,ct);
                    // QUEM FICOU NA PORTA E O PROCESSO QUE ACABAMOS DE INICIAR?
                    //
                    // O PID basta, e e prova mais forte do que reler a linha de comando dele: o
                    // comando foi montado por BuildArguments aqui mesmo, e o processo esta vivo e
                    // com handle aberto neste objeto, entao o PID nao pode ter sido reusado por
                    // outro. Reler o comando so repetiria o que ja sabemos - e custava 3,3s.
                    //
                    // Quando o PID for de OUTRO processo, a inspecao completa continua valendo e e
                    // ela que decide: e exatamente o caso que esta guarda existe para pegar.
                    var pid=await PidEscutandoAsync(ct);
                    if(pid!=verified.Id)
                    {
                        var listener=await InspectListenerAsync(ct);
                        if(listener?.ProcessId!=verified.Id || !IsApprovedCommand(listener.ExecutablePath,SplitCommand(listener.CommandLine).Skip(1).ToArray(),options))
                            throw new PhysicalConnectionException("LOCAL_PORT_UNTRUSTED");
                    }
                    return;
                }
                catch(SocketException){await Task.Delay(200,ct);}
            }
            throw new PhysicalConnectionException("SSH_CONNECT_FAILED");
        }
        catch
        {
            if(owned && verified is {HasExited:false})verified.Kill();
            verified?.Dispose();verified=null;owned=false;throw;
        }
        finally{gate.Release();}
    }

    /// <summary>
    /// Quem escuta a 18761, APENAS o PID - ou nulo quando ninguem escuta.
    /// </summary>
    /// <remarks>
    /// <para>
    /// POR QUE ISTO EXISTE. A inspecao completa lanca um powershell.exe para rodar
    /// Get-NetTCPConnection, e isso custa 3,3 SEGUNDOS medidos nesta estacao em 01/12/2026 - o
    /// carregamento do modulo NetTCPIP, e nao a consulta. Ela era chamada DUAS vezes em cada
    /// primeiro connect: antes de subir o tunel e de novo depois, para confirmar quem ficou na
    /// porta. Eram ~6,6s so nisso, contra 0,7s do proprio SSH.
    /// </para>
    /// <para>
    /// O netstat -ano responde em 45ms e da o PID. Nao da a linha de comando - e e por isso que
    /// ele NAO substitui a inspecao completa, apenas evita precisar dela nos dois casos em que o
    /// PID ja decide: quando ninguem escuta (nao ha o que aprovar) e quando quem escuta e o
    /// processo que ESTE objeto acabou de iniciar, cujo comando nos mesmos montamos.
    /// </para>
    /// <para>
    /// NAO LE O ESTADO DA LINHA. "LISTENING" e traduzido em Windows localizado, e comparar texto
    /// de interface quebraria em pt-BR. O que identifica o socket em escuta sem depender de idioma
    /// e o endereco remoto 0.0.0.0:0.
    /// </para>
    /// </remarks>
    static async Task<int?> PidEscutandoAsync(CancellationToken ct)
    {
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"netstat.exe"))
            {UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true};
        start.ArgumentList.Add("-ano");
        using var process=Process.Start(start)??throw new PhysicalConnectionException("LOCAL_PORT_UNTRUSTED");
        using var limit=CancellationTokenSource.CreateLinkedTokenSource(ct);limit.CancelAfter(TimeSpan.FromSeconds(8));
        var saida=process.StandardOutput.ReadToEndAsync(limit.Token);_=process.StandardError.ReadToEndAsync();
        try
        {
            await process.WaitForExitAsync(limit.Token);
            foreach(var linha in (await saida).Split('\n'))
            {
                var p=linha.Split((char[]?)null,StringSplitOptions.RemoveEmptyEntries);
                if(p.Length<5||!p[0].Equals("TCP",StringComparison.OrdinalIgnoreCase))continue;
                if(p[1]!="127.0.0.1:18761"||p[2]!="0.0.0.0:0")continue;
                if(int.TryParse(p[4],out var pid))return pid;
            }
            return null;
        }
        catch{if(!process.HasExited)process.Kill();throw;}
    }

    sealed record Listener(int ProcessId,string ExecutablePath,string CommandLine);
    static async Task<Listener?> InspectListenerAsync(CancellationToken ct)
    {
        // Local metadata only, filtered to the dedicated loopback listener. No credential APIs or files.
        const string script="$ErrorActionPreference='Stop'; $c=@(Get-NetTCPConnection -State Listen -LocalPort 18761 -ErrorAction SilentlyContinue); if($c.Count -eq 0){'null';exit}; if($c.Count -ne 1 -or $c[0].LocalAddress -ne '127.0.0.1'){throw 'UntrustedListener'}; $p=Get-CimInstance Win32_Process -Filter ('ProcessId='+$c[0].OwningProcess); if($null -eq $p){throw 'UnknownListener'}; @{ProcessId=$p.ProcessId;ExecutablePath=$p.ExecutablePath;CommandLine=$p.CommandLine}|ConvertTo-Json -Compress";
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"WindowsPowerShell","v1.0","powershell.exe"))
            {UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true};
        foreach(var arg in new[]{"-NoProfile","-NonInteractive","-Command",script})start.ArgumentList.Add(arg);
        using var process=Process.Start(start)??throw new PhysicalConnectionException("LOCAL_PORT_UNTRUSTED");
        using var limit=CancellationTokenSource.CreateLinkedTokenSource(ct);limit.CancelAfter(TimeSpan.FromSeconds(12));
        var output=process.StandardOutput.ReadToEndAsync(limit.Token);_=process.StandardError.ReadToEndAsync();
        try
        {
            await process.WaitForExitAsync(limit.Token);
            if(process.ExitCode!=0)throw new PhysicalConnectionException("LOCAL_PORT_UNTRUSTED");
            return JsonSerializer.Deserialize<Listener>(await output);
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
    public void Dispose()
    {
        disposed=true;
        // Only the process started by this instance can be terminated; reused tunnels are preserved.
        if(owned && verified is {HasExited:false})verified.Kill();
        verified?.Dispose();verified=null;
    }
}
