using FugaTES.Aplicacao.Configuracao;
using System.Text.Json;
using System.Security.AccessControl;
using System.Security.Principal;
using FugaTES.Aplicacao.Consultas.Monitor;
using R165AL;
using R165AL.Desktop;

namespace FugaTES.WinForms.Monitor;

public sealed record UnifiedDesktopProfile
{
    public bool PhysicalReadbackEnabled{get;init;}
    public string PlanFile{get;init;}="";
    public Guid IntegrationId{get;init;}
    public string ReadKeyFile{get;init;}="";
    public string ApprovalReference{get;init;}="";
    public LocalReadTunnelOptions? Tunnel{get;init;}
    public bool UnifiedDatabaseReadback{get;init;}
}

// Read-only composition for the main desktop. Does not initialize corporate workers/providers.
public sealed class UnifiedDesktopSession:IDisposable
{
    public const string Release="DEV110-TOLEDO-RECEIPTS-MONITOR-20261028-R1";
    public const string Version="1.2.18";
    private readonly UnifiedDesktopProfile profile;
    private readonly string directory;
    private readonly object readerLock=new();
    private readonly SemaphoreSlim probeGate=new(1,1);
    private readonly CancellationTokenSource closed=new();
    private PhysicalMonitorClient? reader;
    private LocalReadTunnel? tunnel;
    private ManualRetry.RetryCommandDesktopBinding? retryBinding;
    private ManualRetry.AcmManualRetryController? retryController;
    // A porta remota do perfil acompanha o estado de falha para que a mensagem de desconexao
    // mostre o endpoint efetivo (tunel local 18761 -> porta remota declarada) e nao um fixo.
    private PhysicalReadConnection failure;
    private bool disposed;
    public event Action? ConnectionChanged;
    private event Action? RetryChanged;
    public PhysicalReadConnection Connection=>reader?.Connection??failure;
    // O AMBIENTE E DERIVADO. Escrito, este rotulo dizia DEV110 em qualquer desktop - inclusive no
    // do QAS130, que abriu em 09/11/2026 com o titulo certo na barra e o ambiente errado aqui.
    public string EnvironmentDisplay=>Runtime.AmbienteDesktop.Nome+" — PostgreSQL / leitura e comando manual controlado";
    public string Summary=>"Monitor ACM / contratos / H4 / journal / adapters SOAP e REST integrados.\r\n"+
        (profile.UnifiedDatabaseReadback?"PostgreSQL físico 5433 ("+Runtime.AmbienteDesktop.Nome+"): contratos, monitor e MasterData. Natureza identificada por registro.\r\n":"Readback R165AL: PostgreSQL físico 5433 / Guardian SIMULADO; disponibilidade conferida na consulta.\r\n")+
        "Transportadoras e telas existentes preservadas; workers e escritas não são ativados nesta entrada.\r\n"+
        "Reenviar em Contratos e Protocolos REST: comando depende de perfil privado dedicado, janela e autorização unitária no servidor.\r\n"+
        "Callback Toledo: recebimento HTTP persistido e monitor JSON somente leitura; correlação/devolutiva conforme estado físico.\r\n"+
        "Nenhum CREATE, POST SAP, migration ou replay automático.";
    public UnifiedDesktopSession(UnifiedDesktopProfile profile,string directory)
    {this.profile=profile;this.directory=directory;failure=new(){RemoteReadPort=profile.Tunnel?.RemoteReadPort??0};}
    public static UnifiedDesktopSession Load(string directory)
    {
        try
        {
            var path=Path.Combine(directory,"FugaTES.unified.json");
            var profile=File.Exists(path)?JsonSerializer.Deserialize<UnifiedDesktopProfile>(File.ReadAllText(path)):null;
            return new(profile??new(),directory);
        }
        catch{return new(new(),directory);}
    }
    public async Task RefreshConnectionAsync()
    {
        if(disposed || !await probeGate.WaitAsync(0))return;
        try{await GetReader().ConsultarAsync(new(),closed.Token);}
        catch(Exception error) when(!disposed)
        {
            if(reader is null){failure=failure.Failure(error is PhysicalConnectionException e?e.Code:"READ_PROFILE_REQUIRED");ConnectionChanged?.Invoke();}
        }
        catch(OperationCanceledException) when(disposed){}
        catch(ObjectDisposedException) when(disposed){}
        catch(Exception) when(disposed){}
        finally{probeGate.Release();}
    }
    private PhysicalMonitorClient GetReader()
    {
        lock(readerLock)
        {
            ObjectDisposedException.ThrowIf(disposed,this);
            if(reader is not null)return reader;
            if(!profile.PhysicalReadbackEnabled || profile.IntegrationId==Guid.Empty || string.IsNullOrWhiteSpace(profile.ApprovalReference)
                || !Path.IsPathFullyQualified(profile.ReadKeyFile))throw new PhysicalConnectionException("READ_PROFILE_REQUIRED");
            if(profile.Tunnel is not {Enabled:true})throw new PhysicalConnectionException("SSH_BINDING_REQUIRED");
            // A PORTA ESPERADA VEM DO AMBIENTE DESTA JANELA, e nao de um literal.
            //
            // Ate 06/11/2026 isto era "!= (readback ? 18762 : 18761)", com o 18762 do DEV110
            // escrito aqui. O desktop do QAS120, apontado para a porta 18764 do canal DELE,
            // recusava com SSH_BINDING_REQUIRED - "Binding SSH de leitura ausente ou invalido",
            // que nao menciona porta e manda procurar chave, host ou usuario.
            //
            // Era a TERCEIRA copia da mesma regra. Eu converti o receptor e o tunel e escrevi,
            // num comentario, que eram "duas listas" - um numero que nao conferi. A lista agora
            // e uma so, em LeituraPrivadaIngressos.
            var canal=FugaTES.Aplicacao.Configuracao.LeituraPrivadaIngressos.PorAmbiente(ReadEnvironment(directory).Nome);
            var portaEsperada=profile.UnifiedDatabaseReadback
                ? canal?.PortaRemota ?? FugaTES.Aplicacao.Configuracao.LeituraPrivadaIngressos.Dev110.PortaRemota
                : FugaTES.Aplicacao.Configuracao.LeituraPrivadaIngressos.PortaLocal;
            if(profile.Tunnel.RemoteReadPort!=portaEsperada)throw new PhysicalConnectionException("SSH_BINDING_REQUIRED");
            PilotPlan plan;
            try{plan=JsonSerializer.Deserialize<PilotPlan>(File.ReadAllText(Path.GetFullPath(profile.PlanFile,directory)),new JsonSerializerOptions(JsonSerializerDefaults.Web))!;plan.Validate();}
            catch{throw new PhysicalConnectionException("READ_PROFILE_REQUIRED");}
            var keyFile=PrivateReadKeyMetadata.Validate(profile.ReadKeyFile);
            var acl=keyFile.GetAccessControl();
            var ownSid=WindowsIdentity.GetCurrent().User!.Value;
            var allowed=new HashSet<string>{ownSid,"S-1-5-18"};
            if(!acl.AreAccessRulesProtected || acl.GetAccessRules(true,true,typeof(SecurityIdentifier)).Cast<FileSystemAccessRule>()
                .Any(a=>a.AccessControlType==AccessControlType.Allow && !allowed.Contains(a.IdentityReference.Value)))
                throw new PhysicalConnectionException("READ_KEY_ACL_REJECTED");
            // Only the legitimate private read credential is loaded; no database/Guardian credential is consumed.
            Func<CancellationToken,Task>? prepare=null;
            if(profile.Tunnel is {Enabled:true} settings){LocalReadTunnel.BuildArguments(settings);tunnel=new(settings);prepare=tunnel.EnsureAsync;}
            reader=new(new("http://127.0.0.1:18761"),File.ReadAllText(keyFile.FullName).Trim(),plan,profile.IntegrationId,
                new HttpClientHandler{UseProxy=false,AllowAutoRedirect=false,UseCookies=false,UseDefaultCredentials=false},prepare,profile.UnifiedDatabaseReadback,ReadEnvironment(directory));
            reader.ConnectionChanged+=RelayConnection;
            return reader;
        }
    }
    private static AmbienteBanco ReadEnvironment(string directory)
    {
        var file=Path.Combine(directory,"FugaTES.carrier.json");
        if(!File.Exists(file))return AmbientesBanco.Dev110;
        var config=FugaTES.WinForms.Transportadoras.CarrierDesktopProfile.Load(file);
        return AmbientesBanco.PorNome(FugaTES.WinForms.Mm.MmPurchaseOrderComposition.Ambiente(config).Nome)!;
    }
    private void RelayConnection(){if(!disposed)ConnectionChanged?.Invoke();}
    public FrmMonitorMvp CreateMonitor()
    {
        try
        {
    /// <summary>
    /// Quem confere o login desta instalacao: o BANCO do FugaTES, direto.
    /// </summary>
    /// <remarks>
    /// <para>
    /// A tabela <c>fugates.usuario</c> e do proprio FugaTES e existe so para alguem entrar no
    /// sistema - nada nela tem relacao com credencial de SAP, que vive no servidor e por outro
    /// caminho.
    /// </para>
    /// <para>
    /// ATE 01/12/2026 ISTO IA PELA API PRIVADA DE LEITURA, e o texto aqui dizia que o login
    /// herdava de graca a porta, a chave e a validacao de identidade daquele leitor. Era verdade,
    /// e mesmo assim o caminho estava errado: aquela identidade e GET-only por desenho, entao o
    /// cadastro de usuarios nunca poderia GRAVAR por ela. As telas de SD e MM ja alcancavam o
    /// PostgreSQL com papel proprio, tunel e conferencia de identidade; o login passou a fazer o
    /// mesmo, e agora ha um caminho so para o mesmo dado.
    /// </para>
    /// <para>
    /// Perfil, credencial ou grant ausentes NAO deixam entrar: o autenticador devolve o MOTIVO na
    /// mensagem - <c>USUARIO_PERFIL_BANCO_AUSENTE</c>, <c>USUARIO_PAPEL_INVALIDO</c>,
    /// <c>USUARIO_BANCO_SQLSTATE_42501</c> -, porque as tres faltas tem solucoes diferentes e
    /// "indisponivel" faria o operador trocar a propria senha para resolver falta de privilegio.
    /// </para>
    /// </remarks>
    public Autenticacao.IAutenticadorUsuario CriarAutenticador()
    {
        // DIRETO NO BANCO DO FugaTES, desde 01/12/2026, e nao mais pela API privada de leitura.
        //
        // A tabela fugates.usuario e do proprio FugaTES e serve so para alguem entrar no sistema.
        // As telas de SD e MM ja alcancavam o PostgreSQL assim - tunel, papel proprio, conferencia
        // de identidade -, e o login passou a fazer o mesmo: um caminho so para o mesmo dado, e o
        // cadastro de usuarios pode GRAVAR, o que pela API de leitura nunca seria possivel.
        //
        // Nao ha try/catch aqui porque o AutenticadorUsuarioBanco nao lanca: ele devolve o MOTIVO
        // na mensagem, que e o que o operador precisa ler para saber o que falta.
        return new Seguranca.AutenticadorUsuarioBanco();
    }
            var current=GetReader();
            var form=new FrmMonitorMvp(new MonitorOperacionalConsulta(current),current.PreviewSource,lerAcm:current.DetalharAcmAsync,
                leituraExportada:true,estadoFonte:()=>current.Connection.Display,protocolClient:current)
                {Text=Runtime.AmbienteDesktop.Titulo(profile.UnifiedDatabaseReadback?"Monitor ACM — POSTGRESQL REAL — SOMENTE LEITURA":"Monitor ACM — POSTGRESQL REAL / GUARDIAN SIMULADO — SOMENTE LEITURA")};
            void Refresh(){if(!form.IsDisposed&&form.IsHandleCreated)form.BeginInvoke(async()=>await form.RefreshReadbackAsync());}
            RetryChanged+=Refresh;form.FormClosed+=(_,_)=>RetryChanged-=Refresh;return form;
        }
        catch
        {
            return new(new MonitorOperacionalConsulta(new Unavailable()),Runtime.AmbienteDesktop.Nome+" — readback físico indisponível; binding privado requerido")
                {Text=Runtime.AmbienteDesktop.Titulo("Monitor ACM — LEITURA FÍSICA NÃO DISPONÍVEL")};
        }
    }
    public FrmContratosAcm CreateContracts()=>CreateContractsScoped(null);
    public FrmContratosAcm CreateContracts(Guid integrationId)=>CreateContractsScoped(integrationId);
    private FrmContratosAcm CreateContractsScoped(Guid? integrationId)
    {
        try{return new(new FugaTES.Aplicacao.Consultas.ContratosAcm.ContratosAcmConsulta(GetReader()),
            manualRetry:GetRetryClient(),
            retryStateChanged:()=>{RetryChanged?.Invoke();_=RefreshConnectionAsync();},integrationScope:integrationId,sharedRetry:GetRetryController())
            {Text="Contratos ACM — PostgreSQL DEV 5433 — JSON por contrato/item — projeção persistida"};}
        catch{return new(new FugaTES.Aplicacao.Consultas.ContratosAcm.ContratosAcmConsulta(new UnavailableContracts()),operationalBlocker:Connection.Display);}
    }
    private FugaTES.Aplicacao.Servicos.ManualRetry.IAcmManualRetryCommandClient GetRetryClient()
    {
        lock(readerLock)
        {
            ObjectDisposedException.ThrowIf(disposed,this);
            // O AMBIENTE DESTA INSTALACAO VAI JUNTO, e ele sai da frase de aprovacao do perfil
            // unificado - nao do perfil de comandos. Em 10/11/2026 o perfil de comandos do QAS120
            // era copia byte a byte do do DEV110 (porta 18763, credencial do DEV110): um perfil
            // que mente sobre si mesmo nao pode ser a fonte da verdade sobre si mesmo.
            retryBinding??=ManualRetry.RetryCommandDesktopBinding.Load(directory,profile.ReadKeyFile,
                GetReader().DetalharAcmAsync,
                FugaTES.Aplicacao.Configuracao.LeituraPrivadaIngressos.PorAprovacao(profile.ApprovalReference)?.Ambiente);
            return retryBinding.Client;
        }
    }
    private ManualRetry.AcmManualRetryController GetRetryController()
    {
        lock(readerLock){ObjectDisposedException.ThrowIf(disposed,this);return retryController??=new(GetRetryClient());}
    }
    public Guardian.FrmProtocolosPreCadastro CreateProtocols()
    {
        FugaTES.Aplicacao.Consultas.ProtocolosGuardian.IProtocolosPreCadastroReadRepository repository;
        try
        {
            var current=GetReader();
            repository=new Guardian.UnifiedProtocolReadRepository(current,current.DetalharAcmAsync);
        }
        catch { repository=new Guardian.UnifiedProtocolReadRepository(new Unavailable(),(_,_)=>throw new InvalidOperationException("PHYSICAL_READBACK_NOT_CONFIGURED")); }
        var protocols=new Guardian.FrmProtocolosPreCadastro(new FugaTES.Aplicacao.Consultas.ProtocolosGuardian.ProtocolosPreCadastroConsulta(repository),
            abrirContrato:(row,owner)=>{using var form=CreateContracts(row.IntegracaoId);form.Text+=" — contrato "+row.Contrato;form.ShowDialog(owner);})
            {Text="Protocolos de Pré-Cadastro Guardian — PostgreSQL DEV 5433 — leitura GET-only / comando REST dedicado"};
        ManualRetry.ProtocolRestRetryController controller;
        try{controller=new(GetRetryController(),repository,GetReader());}
        catch{controller=new(new(new ManualRetry.ReadOnlyAcmManualRetryClient()),repository,new UnavailableContracts());}
        protocols.ConfigureRestRetry(controller,()=>{RetryChanged?.Invoke();_=RefreshConnectionAsync();});
        void Refresh(){if(!protocols.IsDisposed&&protocols.IsHandleCreated)protocols.BeginInvoke(async()=>await protocols.ConsultarAsync());}
        RetryChanged+=Refresh;protocols.FormClosed+=(_,_)=>RetryChanged-=Refresh;
        return protocols;
    }
    /// <summary>
    /// A tela de usuarios, ligada a leitura real do ambiente.
    /// </summary>
    /// <remarks>
    /// Mesma postura do CriarAutenticador: se o leitor nao sobe, a tela ABRE mesmo assim e mostra
    /// o codigo da falha, em vez de nao abrir. Uma tela que nao abre nao diz se o problema e o
    /// perfil da instalacao, o tunel ou a porta - e e exatamente isso que quem opera precisa saber.
    /// </remarks>
    public FrmUsuarios CreateUsuarios()
    {
        // A tela abre SEMPRE, e sem try/catch: a conexao com o banco e aberta por operacao, pelo
        // proprio repositorio, e o que der errado vira MOTIVO na barra de situacao. Uma tela que
        // nao abre nao diz se falta perfil, credencial ou grant - e as tres tem solucoes
        // diferentes.
        return new FrmUsuarios();
    }
    private Mm.MmRetryController? mmRetryController;
    public FrmPedidosCompraMm CreateMm()
    {
        try
        {
            // Keep shared Desktop publications compatible until the explicit MM cutover.
            if(!Mm.MmPurchaseOrderComposition.IsVmObserver(directory))return new FrmPedidosCompraMm();
            var form=new FrmPedidosCompraMm(ct=>GetReader().ReadMmAsync(ct));
            lock(readerLock)mmRetryController??=new(GetRetryClient() as FugaTES.Aplicacao.Modelos.Mm.IMmRetryCommandClient);
            form.ConfigureRetry(mmRetryController,()=>RetryChanged?.Invoke());return form;
        }
        catch{return new FrmPedidosCompraMm(_=>Task.FromException<FugaTES.Aplicacao.Modelos.Mm.MmRemoteReadback>(new InvalidOperationException("MM_HOST_BINDING_INVALID")));}
    }
    public Toledo.FrmRecebimentosToledo CreateToledoReceipts()
    {
        try{var current=GetReader();return new(current,()=>current.Connection.Display,GetRetryClient() as FugaTES.Aplicacao.Servicos.Recebimento.IComandoReenvioToledoSapClient);}
        catch{return new(new UnavailableToledo(),()=>Connection.Display);}
    }
    private sealed class UnavailableToledo:FugaTES.Aplicacao.Consultas.RecebimentosToledo.IRecebimentosToledoReadRepository
    {
        public Task<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentosToledoSnapshot> ConsultarRecebimentosAsync(string? busca,CancellationToken ct)=>throw new InvalidOperationException("TOLEDO_READ_PROFILE_UNAVAILABLE");
        public Task<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentoToledoDocumento> ObterJsonRecebidoAsync(Guid id,CancellationToken ct)=>throw new InvalidOperationException("TOLEDO_READ_PROFILE_UNAVAILABLE");
    }
    public Transportadoras.MasterdataR3.FrmTransportadoraMasterdata CreateCarriers()
    {
        try{return new(readOnly:true,readDatabase:GetReader().ReadMasterdataAsync);}
        catch{return new(readOnly:true);}
    }
    private sealed class UnavailableContracts:FugaTES.Aplicacao.Consultas.ContratosAcm.IContratosAcmReadRepository
    {
        public Task<IReadOnlyList<FugaTES.Aplicacao.Consultas.ContratosAcm.ContratoAcmLeitura>> ConsultarAsync(string centro,CancellationToken ct)
            =>throw new InvalidOperationException("UNIFIED_DEV_READ_PROFILE_UNAVAILABLE");
    }
    public void Dispose()
    {
        lock(readerLock)
        {
            if(disposed)return;disposed=true;closed.Cancel();
            if(reader is not null){reader.ConnectionChanged-=RelayConnection;reader.Dispose();}
            retryBinding?.Dispose();
            tunnel?.Dispose();
        }
    }
    private sealed class Unavailable:IMonitorReadRepository
    {
        public Task<MonitorSnapshot> ConsultarAsync(MonitorFiltro filter,CancellationToken ct)=>throw new InvalidOperationException("PHYSICAL_READBACK_NOT_CONFIGURED");
        public Task<MonitorDetalhe> DetalharAsync(Guid id,CancellationToken ct)=>throw new InvalidOperationException("PHYSICAL_READBACK_NOT_CONFIGURED");
    }
}

