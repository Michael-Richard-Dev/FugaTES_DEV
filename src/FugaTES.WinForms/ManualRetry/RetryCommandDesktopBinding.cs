using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Persistencia.Consultas.Monitor;
using FugaTES.Aplicacao.Servicos.ManualRetry;
using FugaTES.Infraestrutura.ManualRetry;

namespace FugaTES.WinForms.ManualRetry;

public sealed record RetryCommandDesktopProfile
{
    public bool Enabled{get;init;}
    public bool Homologated{get;init;}
    public string ApprovalReference{get;init;}="";
    public string OperatorSid{get;init;}="";
    public DateTimeOffset UntilUtc{get;init;}
    public string CommandCredentialFile{get;init;}="";
    public LocalRetryCommandTunnelOptions? Tunnel{get;init;}

    /// <summary>
    /// A PORTA E A CREDENCIAL SAO DO AMBIENTE DESTA INSTALACAO, e e ela que manda.
    ///
    /// O QUE FOI ENCONTRADO EM 10/11/2026. O FugaTES.retry-command.json do desktop do QAS120 era
    /// CÓPIA BYTE A BYTE do do DEV110: porta 18763 (a do DEV), referencia de aprovacao do DEV e o
    /// MESMO arquivo de credencial, sob ...\FugaTES\DEV110\command\COMMAND_BEARER. O perfil era
    /// valido em tudo que se conferia - Enabled, Homologated, SID do operador, validade no futuro
    /// -, entao ele CARREGAVA: o botao abria tunel para o servico do DEV110 e perguntava a ele
    /// sobre uma integracao do QAS120. O que impediu o estrago foi aquela integracao nao estar na
    /// lista de aprovacoes do DEV; com ela la, o reenvio teria executado contra o BANCO DO DEV110.
    ///
    /// O AMBIENTE NAO VEM DO PERFIL, DE PROPOSITO. Se viesse, aquele arquivo declararia "DEV110" e
    /// passaria - um perfil que mente sobre si mesmo nao pode ser a fonte da verdade sobre si
    /// mesmo. Vem da frase de aprovacao da instalacao, que o unified.json declara e que ja e
    /// conferida contra o canal de leitura.
    ///
    /// A CREDENCIAL TEM DE MORAR NA PASTA DO AMBIENTE. Porta certa com credencial do vizinho ainda
    /// seria autenticar-se como ele. A convencao ja existia nos tres desktops - a do DEV sob
    /// \DEV110\, as de QAS sob \QAS120\ e \QAS130\ -, e esta guarda passa a exigi-la.
    /// </summary>
    // Local transport admission only. Business approval is resolved exclusively by the server.
    public AcmRetryCommandBinding Validate(string currentSid,DateTimeOffset now,string applicationDirectory,string readKeyFile,string? ambienteDaInstalacao=null)
    {
        if(!Enabled||!Homologated||!AcmManualRetryPolicy.Evidence(ApprovalReference)||OperatorSid!=currentSid||
            !currentSid.StartsWith("S-1-5-21-",StringComparison.Ordinal)||UntilUtc.Offset!=TimeSpan.Zero||now>=UntilUtc||Tunnel is null)
            throw new InvalidOperationException("RETRY_COMMAND_PROFILE_REJECTED");
        // Ambiente desconhecido nao e motivo para ABRIR: sem saber de quem e a instalacao, nao ha
        // como dizer que a porta e dela. Recusa, e o codigo diz o que falta.
        if(ComandoRetryIngressos.Por(ambienteDaInstalacao) is not {} canal||
            !string.Equals(canal.Ambiente,ambienteDaInstalacao,StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("RETRY_COMMAND_ENVIRONMENT_UNKNOWN");
        if(Tunnel.RemoteCommandPort!=canal.Porta)
            throw new InvalidOperationException("RETRY_COMMAND_PORT_NOT_OF_ENVIRONMENT");
        if(!CredencialEDoAmbiente(CommandCredentialFile,canal.Ambiente))
            throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_NOT_OF_ENVIRONMENT");
        LocalRetryCommandTunnel.BuildArguments(Tunnel);
        RetryCommandCredential.ValidatePath(CommandCredentialFile,applicationDirectory,readKeyFile,Tunnel.IdentityFile,Tunnel.KnownHostsFile);
        // O DESTINO E A PONTA LOCAL DO TUNEL DESTE AMBIENTE. Era o literal 18763: num desktop de
        // QAS o cliente falaria com a ponta local do DEV110 se ela estivesse aberta na mesma
        // maquina - e funcionaria, reprocessando contra o banco do DEV. O BuildArguments acima ja
        // recusou porta fora da tabela, entao aqui ela e confiavel.
        return new(new Uri("http://127.0.0.1:"
            +Tunnel.LocalCommandPort.ToString(System.Globalization.CultureInfo.InvariantCulture)),
            true,ApprovalReference,currentSid,UntilUtc);
    }

    /// <summary>
    /// A credencial mora numa pasta com o NOME do ambiente - um segmento exato do caminho.
    ///
    /// Segmento exato, e nao "contem o texto": "C:\x\DEV110-backup\k" nao e a pasta do DEV110, e
    /// "...\QAS120\command\k" e. Comparacao sem caixa porque o Windows nao distingue.
    /// </summary>
    public static bool CredencialEDoAmbiente(string? caminho,string ambiente)
    {
        if(string.IsNullOrWhiteSpace(caminho)||!Path.IsPathFullyQualified(caminho))return false;
        for(var pasta=new FileInfo(Path.GetFullPath(caminho)).Directory;pasta is not null;pasta=pasta.Parent)
            if(string.Equals(pasta.Name,ambiente,StringComparison.OrdinalIgnoreCase))return true;
        return false;
    }
}

public static class RetryCommandCredential
{
    public static void ValidatePath(string path,string applicationDirectory,params string[] otherCredentials)
    {
        if(!Path.IsPathFullyQualified(path)||path.StartsWith(@"\\",StringComparison.Ordinal)||path.Skip(2).Contains(':')||path.Any(char.IsControl))
            throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_PATH_REJECTED");
        var full=Path.GetFullPath(path);
        var package=Path.TrimEndingDirectorySeparator(Path.GetFullPath(applicationDirectory));
        if(full.Equals(package,StringComparison.OrdinalIgnoreCase)||full.StartsWith(package+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)||
            otherCredentials.Any(other=>!string.IsNullOrWhiteSpace(other)&&Path.IsPathFullyQualified(other)&&full.Equals(Path.GetFullPath(other),StringComparison.OrdinalIgnoreCase)))
            throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_PATH_REJECTED");
        for(var parent=new FileInfo(full).Directory;parent is not null;parent=parent.Parent)
            if(HasGitMetadata(parent.FullName))
                throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_PATH_REJECTED");
    }

    static bool HasGitMetadata(string directory)
    {
        try{_ = File.GetAttributes(Path.Combine(directory,".git"));return true;}
        catch(FileNotFoundException){return false;}
        catch(DirectoryNotFoundException){return false;}
        // Access-denied metadata is not proof that this path is outside a checkout.
    }
    public static void ValidateAcl(FileSecurity acl,string currentSid)
    {
        var rules=acl.GetAccessRules(true,true,typeof(SecurityIdentifier)).Cast<FileSystemAccessRule>().ToArray();
        var allowed=new HashSet<string>(StringComparer.Ordinal){currentSid,"S-1-5-18"};
        if(!acl.AreAccessRulesProtected||rules.Any(rule=>rule.IsInherited||!allowed.Contains(rule.IdentityReference.Value))||
            !rules.Any(rule=>rule.AccessControlType==AccessControlType.Allow&&rule.IdentityReference.Value==currentSid&&(rule.FileSystemRights&FileSystemRights.ReadData)!=0)||
            rules.Any(rule=>rule.AccessControlType==AccessControlType.Deny&&rule.IdentityReference.Value==currentSid&&(rule.FileSystemRights&FileSystemRights.ReadData)!=0))
            throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_ACL_REJECTED");
    }

    // Invoked only by the legitimate desktop runtime, after the profile/current SID/path checks.
    internal static string Load(string path,string currentSid)
    {
        for(FileSystemInfo? entry=new FileInfo(path);entry is not null;entry=entry is FileInfo file?file.Directory:((DirectoryInfo)entry).Parent)
            if((entry.Attributes&FileAttributes.ReparsePoint)!=0)throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_LINK_REJECTED");
        var info=new FileInfo(path);
        if((info.Attributes&FileAttributes.Directory)!=0||info.Length is <32 or >4096)
            throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_REJECTED");
        using var stream=new FileStream(info.FullName,FileMode.Open,FileAccess.Read,FileShare.Read);
        var acl=info.GetAccessControl(AccessControlSections.Access|AccessControlSections.Owner);
        ValidateAcl(acl,currentSid);
        var owner=acl.GetOwner(typeof(SecurityIdentifier))?.Value;
        if(owner!=currentSid&&owner!="S-1-5-18")throw new InvalidOperationException("RETRY_COMMAND_CREDENTIAL_OWNER_REJECTED");
        using var reader=new StreamReader(stream,new UTF8Encoding(false,true),true,4096);
        return reader.ReadToEnd().Trim();
    }
}

// Owned by UnifiedDesktopSession, never by an individual form. No Guardian/SAP or DB client is composed here.
public sealed class RetryCommandDesktopBinding:IDisposable
{
    readonly AuthenticatedAcmRetryCommandClient? command;
    readonly LocalRetryCommandTunnel? tunnel;
    public IAcmManualRetryCommandClient Client{get;}
    RetryCommandDesktopBinding(IAcmManualRetryCommandClient client,LocalRetryCommandTunnel? tunnel=null)
    {Client=client;command=client as AuthenticatedAcmRetryCommandClient;this.tunnel=tunnel;}

    /// <summary>
    /// FALHAR FECHADO CONTINUA, MAS DEIXA DE SER MUDO.
    ///
    /// Ate 10/11/2026 qualquer falha aqui - perfil ausente, desligado, ACL, SID, validade, tunel -
    /// caia no mesmo cliente somente-leitura, sem uma palavra. Na tela isso aparecia como um botao
    /// "Reenviar" clicavel que nao fazia nada e nao dizia nada; o operador clicava todas as noites
    /// e ia criar o protocolo a mao no Postman. "Nunca funciona" era literal, e o sistema nunca
    /// contou por que.
    ///
    /// O QUE PASSA A SAIR E UM CODIGO, NUNCA UM DIAGNOSTICO. Os codigos RETRY_COMMAND_* sao os que
    /// as proprias guardas lancam: eles nomeiam a condicao sem revelar caminho, ACL, SID,
    /// credencial ou qualquer valor. Excecao de outra origem - E/S, JSON malformado - vira um
    /// codigo generico, porque a MENSAGEM dela poderia carregar caminho ou conteudo do arquivo.
    /// Falhar fechado e proteger o segredo; ficar calado nao era nenhuma das duas coisas.
    /// </summary>
    public static RetryCommandDesktopBinding Load(string applicationDirectory,string readKeyFile,Func<Guid,CancellationToken,Task<MonitorAcmDetalhe>>? read=null,string? ambienteDaInstalacao=null)
    {
        LocalRetryCommandTunnel? tunnel=null;
        try
        {
            var path=Path.Combine(applicationDirectory,"FugaTES.retry-command.json");
            if(!File.Exists(path))return new(new ReadOnlyAcmManualRetryClient(read,"RETRY_COMMAND_PROFILE_AUSENTE"));
            var profileInfo=new FileInfo(path);
            if(profileInfo.Length is <2 or >16384||(profileInfo.Attributes&FileAttributes.ReparsePoint)!=0)
                throw new InvalidOperationException("RETRY_COMMAND_PROFILE_REJECTED");
            var profile=JsonSerializer.Deserialize<RetryCommandDesktopProfile>(File.ReadAllText(path));
            if(profile is not{Enabled:true})return new(new ReadOnlyAcmManualRetryClient(read,"RETRY_COMMAND_PROFILE_DESLIGADO"));
            var sid=WindowsIdentity.GetCurrent().User?.Value??"";
            var binding=profile.Validate(sid,TimeProvider.System.GetUtcNow(),applicationDirectory,readKeyFile,ambienteDaInstalacao);
            var credential=RetryCommandCredential.Load(profile.CommandCredentialFile,sid);
            tunnel=new(profile.Tunnel!);
            var client=new AuthenticatedAcmRetryCommandClient(binding,credential,TimeProvider.System,prepare:tunnel.EnsureAsync);
            return new(client,tunnel);
        }
        catch(Exception erro)
        {
            tunnel?.Dispose();
            // Fail closed without rendering raw authentication/path/transport diagnostics or secret values.
            // So o CODIGO das nossas proprias guardas atravessa; mensagem de excecao alheia, nunca.
            var motivo=erro is InvalidOperationException&&erro.Message.StartsWith("RETRY_COMMAND_",StringComparison.Ordinal)
                &&erro.Message.Length<=64&&erro.Message.All(c=>char.IsAsciiLetterUpper(c)||c=='_')
                ?erro.Message:"RETRY_COMMAND_PERFIL_ILEGIVEL";
            return new(new ReadOnlyAcmManualRetryClient(read,motivo));
        }
    }
    public void Dispose(){command?.Dispose();tunnel?.Dispose();}
}



