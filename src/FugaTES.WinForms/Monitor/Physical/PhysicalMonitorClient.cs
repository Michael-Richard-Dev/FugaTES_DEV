using FugaTES.Aplicacao.Configuracao;
using System.Text.Json;
using FugaTES.Aplicacao.Transportadoras.Catalogo;
using FugaTES.Aplicacao.Emissores.Catalogo;
using System.Net.Http.Json;
using FugaTES.Aplicacao.Consultas.Monitor;
using FugaTES.Persistencia.Consultas.Monitor;
using FugaTES.WinForms.Monitor;
using FugaTES.Aplicacao.Consultas.ContratosAcm;
using FugaTES.Persistencia.Consultas.UnifiedDev;

namespace R165AL.Desktop;

// Read connector only. Guardian credentials, adapters and write routes stay off Windows.
public sealed class PhysicalMonitorClient : IMonitorReadRepository, IContratosAcmReadRepository, IGuardianProtocolClient, FugaTES.Aplicacao.Consultas.RecebimentosToledo.IRecebimentosToledoReadRepository, FugaTES.Aplicacao.Consultas.RecebimentosToledo.IToledoSapJsonReadRepository, ICarrierCatalogReadClient, IEmitterCatalogReadClient, IDisposable
{
    private readonly HttpClient http;
    private readonly PilotPlan plan;
    private readonly Guid id;
    private readonly bool unified;
    private readonly AmbienteBanco ambiente;
    public bool IsPilotOnly=>!unified;
    private readonly Func<CancellationToken,Task>? prepareRead;
    public PhysicalReadConnection Connection{get;private set;}=new();
    public event Action? ConnectionChanged;
    public bool Configured => false;
    public bool PreviewAvailable => true;
    public string PreviewSource => unified?"POSTGRESQL DEV REAL / API PRIVADA / NATUREZA POR REGISTRO":"R165AL POSTGRESQL REAL / GUARDIAN SIMULADO / API SOMENTE LEITURA";
    public string LockReason => "ENVIO MANUAL PROIBIDO - TESTE FISICO UNITARIO";

    public PhysicalMonitorClient(Uri endpoint, string readKey, PilotPlan plan, Guid id, HttpMessageHandler handler,
        Func<CancellationToken,Task>? prepareRead=null,bool unified=false,AmbienteBanco? ambiente=null)
    {
        plan.Validate();
        if (endpoint.Scheme != "http" || endpoint.Host != "127.0.0.1" || endpoint.Port != 18761 ||
            endpoint.AbsolutePath != "/" || !string.IsNullOrEmpty(endpoint.Query) || !string.IsNullOrEmpty(endpoint.Fragment) ||
            !string.IsNullOrEmpty(endpoint.UserInfo) || string.IsNullOrWhiteSpace(readKey) || readKey.Any(char.IsControl) || id == Guid.Empty)
            throw new InvalidOperationException("R165AL_PRIVATE_READ_BINDING_REQUIRED");
        this.plan = plan; this.id = id;this.prepareRead=prepareRead;this.unified=unified;this.ambiente=ambiente??AmbientesBanco.Dev110;
        http = new HttpClient(handler, true) { BaseAddress = endpoint, Timeout = TimeSpan.FromSeconds(8), MaxResponseContentBufferSize = unified?4194304:262144 };
        http.DefaultRequestHeaders.Add("X-R165AL-Read-Key", readKey);
    }

    private async Task<PhysicalFrame> ReadAsync(CancellationToken ct)
    {
        try
        {
        if(prepareRead is not null)await prepareRead(ct);
        using var response = await http.GetAsync($"/r165al/readback/{id:D}", ct);
        if(response.StatusCode is System.Net.HttpStatusCode.Unauthorized or System.Net.HttpStatusCode.Forbidden)
            throw new PhysicalConnectionException("READ_KEY_REJECTED");
        if(response.StatusCode==System.Net.HttpStatusCode.NotFound)throw new PhysicalConnectionException("INTEGRATION_NOT_FOUND");
        response.EnsureSuccessStatusCode();
        var data = await response.Content.ReadFromJsonAsync<PhysicalFrame>(ct)
            ?? throw new InvalidOperationException("R165AL_READBACK_EMPTY");
        data.Validate(plan, id,ambiente);
        Connection=new(){Connected=true,Cluster=data.Cluster,ServerPort=data.Port,Database=data.Database,Role=data.Role,
            LastSuccessUtc=data.CapturedUtc,Message="Leitura física validada pela API privada."};
        ConnectionChanged?.Invoke();
        return data;
        }
        catch(Exception error) when(!ct.IsCancellationRequested)
        {
            var code=error is PhysicalConnectionException specific?specific.Code:
                error is OperationCanceledException?"READBACK_TIMEOUT":
                error is InvalidOperationException?error.Message:"BACKEND_UNAVAILABLE";
            Connection=Connection.Failure(code);ConnectionChanged?.Invoke();throw;
        }
    }

    public async Task<MonitorSnapshot> ConsultarAsync(MonitorFiltro filter, CancellationToken ct)
    {
        if(unified)
        {
            var snapshot=await ReadUnifiedAsync<MonitorSnapshot>("monitor",null,ct);
            bool M(string? f,string? value)=>string.IsNullOrWhiteSpace(f)||value?.Contains(f.Trim(),StringComparison.OrdinalIgnoreCase)==true;
            return snapshot with {Integracoes=snapshot.Integracoes.Where(r=>M(filter.Documento,r.Documento)&&M(filter.CorrelationId,r.CorrelationId)&&M(filter.Estado,r.EstadoMotor)&&
                (M(filter.Operacao,r.Operacao)||M(filter.Operacao,r.Fluxo))&&(filter.De is null||r.CriadoEm>=filter.De)&&(filter.Ate is null||r.CriadoEm<=filter.Ate)&&
                (filter.Grupo=="TODOS"||filter.Grupo=="FALHAS"&&r.EstadoMotor is "FALHA_DEFINITIVA" or "AGUARDANDO_REPROCESSAMENTO"||
                filter.Grupo=="INDETERMINADOS"&&r.EstadoMotor=="RESULTADO_INDETERMINADO"||filter.Grupo=="PENDENTES"&&(r.StatusFuncional=="AGUARDANDO_CALLBACK"||r.EstadoMotor is "PENDENTE" or "EM_PROCESSAMENTO" or "AGUARDANDO_ACAO_MANUAL" or "AGUARDANDO_REPROCESSAMENTO" or "RESULTADO_INDETERMINADO"))).ToArray()};
        }
        var f = await ReadAsync(ct);
        bool Match(string? value, string? actual) => string.IsNullOrWhiteSpace(value) || actual?.Contains(value.Trim(), StringComparison.OrdinalIgnoreCase) == true;
        var included = Match(filter.Documento, f.Contract) && Match(filter.CorrelationId, f.CorrelationId) &&
            Match(filter.Estado, f.State) && Match(filter.Operacao, "SAP_CONTRATO_TOLEDO") &&
            (filter.De is null || f.CreatedUtc >= filter.De) && (filter.Ate is null || f.CreatedUtc <= filter.Ate) &&
            (filter.Grupo == "TODOS" || filter.Grupo == "FALHAS" && f.State == "FALHA_DEFINITIVA" ||
             filter.Grupo == "INDETERMINADOS" && f.State == "RESULTADO_INDETERMINADO" ||
             filter.Grupo == "PENDENTES" && f.State is "PENDENTE" or "EM_PROCESSAMENTO" or "AGUARDANDO_REPROCESSAMENTO" or "AGUARDANDO_ACAO_MANUAL");
        return new(true, false, included ? [new MonitorIntegracao {
            IntegracaoId = id, Documento = f.Contract, Operacao = "SAP_CONTRATO_TOLEDO", CorrelationId = f.CorrelationId,
            EstadoMotor = f.State, CriadoEm = f.CreatedUtc, Tentativa = f.AttemptId,
            Fluxo = "R165AL GUARDIAN SIMULADO", StatusFuncional = f.Status, EtapaFuncional = f.Stage,
            ProtocoloGuardian = f.Protocol, UltimoErro = f.Error, UltimoResultado = "POSTGRESQL REAL; GUARDIAN SIMULADO"
        }] : []);
    }

    public async Task<MonitorAcmDetalhe> DetalharAcmAsync(Guid target, CancellationToken ct)
    {
        if(unified)return await ReadUnifiedAsync<MonitorAcmDetalhe>("detail",target.ToString("D"),ct);
        if (target != id) throw new InvalidOperationException("R165AL_FOREIGN_INTEGRATION");
        var f = await ReadAsync(ct);
        return new(new([], [], []), new MonitorAcmDados {
            ContratosDisponiveis = true, Contrato = f.Contract, Centro = "3011", Versao = f.H4Version,
            CodigoGuardian = f.ConfirmedCode, Referencia = f.Reference, Protocolo = f.H4Protocol, RecebidoEm = f.CreatedUtc
        });
    }
    public async Task<MonitorDetalhe> DetalharAsync(Guid target, CancellationToken ct) => (await DetalharAcmAsync(target, ct)).Detalhe;

    public async Task<GuardianProtocolSnapshot> PreviewAsync(Guid target, CancellationToken ct)
    {
        if(unified)
        {
            var v=await ReadUnifiedAsync<DevProtocolView>("protocol",target.ToString("D"),ct);
            if(v.Integration.IntegracaoId!=target)throw new InvalidOperationException("UNIFIED_DEV_FOREIGN_INTEGRATION");
            var storedProtocol=v.Acm.Protocolo??v.Integration.ProtocoloGuardian;
            return new(){IntegrationId=target,Contract=v.Acm.Contrato??v.Integration.Documento??"",Version=checked((int)(v.Acm.Versao??0)),
                CanSend=false,BlockCode=LockReason,State=v.Integration.EstadoMotor,ProtocolId=long.TryParse(storedProtocol,out var number)?number:null,
                AuthenticationContext=v.Origin,Method="GET READ ONLY",Endpoint=http.BaseAddress+"dev/read/protocol",
                SafeBusinessMessage="Estado persistido; nenhuma chamada empresarial executada nesta consulta.",
                LocalSimulationDetails=$"POSTGRESQL REAL | {FugaTES.WinForms.Runtime.AmbienteDesktop.BancoNaTela} | porta física 5433\r\nNatureza: {v.Origin}\r\nContrato: {v.Acm.Contrato??v.Integration.Documento}\r\nIntegrationId: {target}\r\nH4v{v.Acm.Versao?.ToString()??"-"} | Estado: {v.Integration.EstadoMotor}\r\n{(v.KnownSynthetic?"Protocolo SIMULADO":"Protocolo Guardian conforme persistência")}: {storedProtocol??"-"}\r\nOrigem da entrega SAP não é inferida da presença do registro. Sem POST ou replay."};
        }
        if (target != id) throw new GuardianProtocolException("R165AL_FOREIGN_INTEGRATION");
        var f = await ReadAsync(ct);
        return new() {
            IntegrationId = id, Contract = f.Contract, Version = 1, SnapshotFingerprint = f.Fingerprint,
            PayloadJson = f.PayloadJson, CanSend = false, BlockCode = LockReason, State = f.State,
            Method = "GET READBACK", Endpoint = http.BaseAddress + $"r165al/readback/{id:D}",
            AuthenticationContext = "BACKEND PRIVADO - GUARDIAN SIMULADO", ProtocolId = long.TryParse(f.Protocol, out var protocol) ? protocol : null,
            SafeBusinessMessage = "Resultado persistido do teste sintetico. Nao houve chamada Guardian real.",
            LocalSimulationDetails = $"POSTGRESQL REAL / GUARDIAN SIMULADO\r\nContrato sintetico: {f.Contract}\r\nIntegrationId: {id}\r\nCorrelacao: {f.CorrelationId}\r\nH4v{f.H4Version} | Fingerprint: {f.Fingerprint}\r\nMotor: {f.State} | Journal: {f.Stage} / {f.Status}\r\nProtocolo SIMULADO persistido: {f.Protocol ?? "-"}\r\nTentativas fisicas: {f.Attempts} | Fencing: {f.Fencing}\r\nReinicio verificado: {f.RestartVerified}\r\nLeitura PostgreSQL READ ONLY: {f.CapturedUtc:O}\r\nHistorico detalhado nao consultado. Nenhuma entrega SAP ou Guardian real."
        };
    }

    public Task<GuardianProtocolSnapshot> SendAsync(Guid target, string hash, string previewId, bool confirm, CancellationToken ct)
        => Task.FromException<GuardianProtocolSnapshot>(new GuardianProtocolException("R165AL_MANUAL_SEND_FORBIDDEN"));
    public void Dispose() => http.Dispose();
    Task<IReadOnlyList<ContratoAcmLeitura>> IContratosAcmReadRepository.ConsultarAsync(string centro,CancellationToken ct)=>ReadContractsAsync(centro,ct);
    public Task<IReadOnlyList<ContratoAcmLeitura>> ReadContractsAsync(string centro,CancellationToken ct)
        =>ReadUnifiedAsync<IReadOnlyList<ContratoAcmLeitura>>("contracts",centro,ct);
    public async Task<FugaTES.Aplicacao.Modelos.Mm.MmRemoteReadback> ReadMmAsync(CancellationToken ct)
    {
        var view=await ReadUnifiedAsync<FugaTES.Aplicacao.Modelos.Mm.MmRemoteReadback>("mm",null,ct);
        try { FugaTES.Infraestrutura.Mm.MmFileSnapshotStore.Validate(view.Snapshot); }
        catch(Exception error) when(error is InvalidOperationException or System.Text.Json.JsonException or ArgumentException or NullReferenceException)
        { throw new PhysicalConnectionException("MM_VM_OBSERVATION_DOCUMENT_REJECTED",resourceOnly:true); }
        if(AmbientesSap.Por(view.Snapshot.Origin,view.Snapshot.Client)?.Nome!=ambiente.Nome||view.Provenance!="VM_SNAPSHOT_NOT_JOURNAL"||view.Snapshot.RuntimeMode!="VM"||!MaquinasAprovadas.EhMaquinaDe(ambiente,view.Snapshot.Host)||view.Snapshot.IntervalSeconds!=180||view.ReadAtUtc>DateTimeOffset.UtcNow.AddSeconds(5)||DateTimeOffset.UtcNow-view.ReadAtUtc>TimeSpan.FromSeconds(30))
            throw new PhysicalConnectionException("MM_VM_OBSERVATION_SCOPE_REJECTED",resourceOnly:true);
        return view;
    }
    public Task<DevMasterdataSnapshot> ReadMasterdataAsync(string? bp,CancellationToken ct)
        =>ReadUnifiedAsync<DevMasterdataSnapshot>("masterdata",bp,ct);

    // A LEITURA DE USUARIOS SAIU DAQUI em 01/12/2026, no mesmo dia em que entrou. Ela ia pela API
    // privada porque eu tinha tomado "o desktop nao tem credencial de banco" por regra do sistema,
    // quando e regra apenas do caminho do login. O cadastro de usuarios passou a ler e gravar pela
    // conexao direta, como SD e MM - ver ConexaoUsuariosPostgreSql.
    //
    // O recurso "usuarios" continua existindo no servidor, publicado em DEV110 e QAS110 e inofensivo.
    // Nao o removi do lado servidor para nao mexer de novo num arquivo que carrega trabalho nao
    // commitado de outra frente; ele deixa de ser chamado, e e isso que importa aqui.
    public Task<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentosToledoSnapshot> ConsultarRecebimentosAsync(string? busca,CancellationToken ct)
        =>ReadUnifiedAsync<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentosToledoSnapshot>("toledo",FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentosToledoFiltro.Normalizar(busca),ct);
    public async Task<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentoToledoDocumento> ObterJsonRecebidoAsync(Guid reciboId,CancellationToken ct)
    {
        if(reciboId==Guid.Empty)throw new ArgumentException("ReciboId invalido.");
        var data=await ReadUnifiedAsync<FugaTES.Aplicacao.Consultas.RecebimentosToledo.RecebimentoToledoDocumento>("toledo-json",reciboId.ToString("D"),ct);
        if(data.ReciboId!=reciboId)throw new InvalidOperationException("TOLEDO_READ_FOREIGN_RECEIPT");
        return data;
    }
    public async Task<FugaTES.Aplicacao.Consultas.RecebimentosToledo.ToledoSapJsonFonte> ObterFonteJsonSapAsync(Guid reciboId,CancellationToken ct)
    {
        if(reciboId==Guid.Empty)throw new ArgumentException("ReciboId invalido.");
        var data=await ReadUnifiedAsync<FugaTES.Aplicacao.Consultas.RecebimentosToledo.ToledoSapJsonFonte>("toledo-sap-json",reciboId.ToString("D"),ct);
        if(data.Original.ReciboId!=reciboId)throw new InvalidOperationException("TOLEDO_READ_FOREIGN_RECEIPT");
        return data;
    }
    Task<CarrierCatalogSnapshot> ICarrierCatalogReadClient.ReadAsync(CancellationToken ct)=>ReadCarrierCatalogAsync(ct);
    public async Task<CarrierCatalogSnapshot> ReadCarrierCatalogAsync(CancellationToken ct)
    {
        RequireCarrierCatalogScope();
        var snapshot=await ReadUnifiedAsync<CarrierCatalogSnapshot>("carriers",null,ct);
        if(snapshot.Environment!="QAS130"||snapshot.SapOrigin!=AmbientesSap.Qas130.Origem||snapshot.SapClient!="130"||snapshot.IntervalSeconds!=180)
            throw new PhysicalConnectionException("CARRIER_CATALOG_SCOPE_REJECTED",resourceOnly:true);
        return snapshot;
    }
    public async Task<CarrierCatalogRow?> ReadDetailAsync(string businessPartner,CancellationToken ct)
    {
        RequireCarrierCatalogScope();
        if(string.IsNullOrEmpty(businessPartner)||businessPartner.Length>10||!businessPartner.All(c=>char.IsAsciiLetterOrDigit(c)||c is '_' or '-'))
            throw new ArgumentException("CARRIER_BP_INVALID",nameof(businessPartner));
        var row=await ReadUnifiedAsync<CarrierCatalogRow?>("carrier-detail",businessPartner,ct,allowNull:true);
        if(row is not null&&row.BusinessPartner!=businessPartner)throw new PhysicalConnectionException("CARRIER_DETAIL_IDENTITY_MISMATCH",resourceOnly:true);
        return row;
    }
    Task<EmitterCatalogSnapshot> IEmitterCatalogReadClient.ReadAsync(CancellationToken ct)=>ReadEmitterCatalogAsync(ct);
    public async Task<EmitterCatalogSnapshot> ReadEmitterCatalogAsync(CancellationToken ct)
    {
        RequireEmitterCatalogScope();
        var snapshot=await ReadUnifiedAsync<EmitterCatalogSnapshot>("emitters",null,ct);
        if(snapshot.Environment!="QAS130"||snapshot.SapOrigin!=AmbientesSap.Qas130.Origem||snapshot.SapClient!="130"||
            snapshot.IntervalSeconds!=180||snapshot.Rows is null||snapshot.Rows.Count>10000||
            snapshot.Rows.Any(r=>r is null||!ValidEmitterBp(r.BusinessPartner))||
            snapshot.Rows.Select(r=>r.BusinessPartner).Distinct(StringComparer.Ordinal).Count()!=snapshot.Rows.Count)
            throw new PhysicalConnectionException("EMITTER_CATALOG_SCOPE_REJECTED",resourceOnly:true);
        if(DateTimeOffset.UtcNow-snapshot.CapturedUtc>TimeSpan.FromMinutes(10))
            snapshot=snapshot with{WorkerEnabled=false,PublicationEnabled=false,SourceComplete=false,ErrorCode="EMITTER_CATALOG_STALE"};
        return snapshot;
    }
    async Task<EmitterCatalogRow?> IEmitterCatalogReadClient.ReadDetailAsync(string businessPartner,CancellationToken ct)
    {
        RequireEmitterCatalogScope();
        if(!ValidEmitterBp(businessPartner))throw new ArgumentException("EMITTER_BP_INVALID",nameof(businessPartner));
        var row=await ReadUnifiedAsync<EmitterCatalogRow?>("emitter-detail",businessPartner,ct,allowNull:true);
        if(row is not null&&row.BusinessPartner!=businessPartner)
            throw new PhysicalConnectionException("EMITTER_DETAIL_IDENTITY_MISMATCH",resourceOnly:true);
        return row;
    }
    static bool ValidEmitterBp(string? bp)=>bp is {Length:>0 and <=10}&&bp.All(c=>char.IsAsciiLetterOrDigit(c)||c is '_' or '-');
    void RequireEmitterCatalogScope()
    {
        if(!unified||ambiente!=AmbientesBanco.Qas130)throw new PhysicalConnectionException("EMITTER_CATALOG_QAS130_REQUIRED",resourceOnly:true);
    }
    void RequireCarrierCatalogScope()
    {
        if(!unified||ambiente!=AmbientesBanco.Qas130)throw new PhysicalConnectionException("CARRIER_CATALOG_QAS130_REQUIRED",resourceOnly:true);
    }
    /// <summary>
    /// Confere login e senha no banco DESTE ambiente, pela mesma API privada e pelo mesmo tunel de
    /// todas as leituras. A credencial vai no CORPO, nunca na rota; a resposta traz o veredito e a
    /// identidade do banco, e <see cref="ReadUnifiedAsync"/> recusa envelope de outro ambiente.
    /// </summary>
    public Task<VerificacaoLogin> VerificarLoginAsync(string login,string senha,CancellationToken ct)
        =>ReadUnifiedAsync<VerificacaoLogin>("login",null,ct,corpo:new{login,senha});
    private sealed record MmReadFailure(string? Scope,string? Code,DevDatabaseIdentity? Identity);
    async Task<T> ReadUnifiedAsync<T>(string resource,string? selector,CancellationToken ct,bool allowNull=false,object? corpo=null)
    {
        if(!unified)throw new PhysicalConnectionException("UNIFIED_DEV_ROUTE_UNAVAILABLE");
        try
        {
            if(prepareRead is not null)await prepareRead(ct);
            var path="/dev/read/"+resource+(selector is null?"":"?selector="+Uri.EscapeDataString(selector));
            // Corpo nulo mantem o GET de sempre. Com corpo, vai POST - e so a verificacao de login
            // manda corpo, justamente para a senha nao andar na rota.
            using var response=corpo is null?await http.GetAsync(path,ct):await http.PostAsJsonAsync(path,corpo,ct);
            if(response.StatusCode is System.Net.HttpStatusCode.Unauthorized or System.Net.HttpStatusCode.Forbidden)throw new PhysicalConnectionException("READ_KEY_REJECTED");
            if(response.StatusCode==System.Net.HttpStatusCode.NotFound)throw new PhysicalConnectionException("UNIFIED_DEV_ROUTE_UNAVAILABLE");
            if(resource=="mm"&&response.StatusCode==System.Net.HttpStatusCode.ServiceUnavailable)
            {
                // A scoped failure is trusted only after the API proves the same physical read identity.
                var failure=await response.Content.ReadFromJsonAsync<MmReadFailure>(ct);
                if(failure?.Scope=="mm"&&failure.Code is "MM_VM_OBSERVATION_SCOPE_REJECTED" or "MM_VM_OBSERVATION_DOCUMENT_REJECTED" or "MM_VM_OBSERVATION_UNAVAILABLE" or "MM_VM_OBSERVATION_NOT_CONFIGURED")
                {
                    if(failure.Identity is null)throw new PhysicalConnectionException("UNIFIED_DEV_DATABASE_IDENTITY_REJECTED");
                    failure.Identity.Validate(ambiente);
                    throw new PhysicalConnectionException(failure.Code,resourceOnly:true);
                }
            }
            response.EnsureSuccessStatusCode();
            DevReadEnvelope<T> envelope;
            if(resource=="mm")
            {
                // Validate physical identity independently of the MM document schema.
                var document=await response.Content.ReadFromJsonAsync<System.Text.Json.JsonElement>(ct);
                var identity=document.GetProperty("identity").Deserialize<DevDatabaseIdentity>(System.Text.Json.JsonSerializerOptions.Web)
                    ??throw new PhysicalConnectionException("UNIFIED_DEV_DATABASE_IDENTITY_REJECTED");
                identity.Validate(ambiente);
                try
                {
                    var data=document.GetProperty("data").Deserialize<T>(System.Text.Json.JsonSerializerOptions.Web);
                    if(data is null)throw new InvalidOperationException();
                    envelope=new(identity,data);
                }
                catch(Exception error) when(error is System.Text.Json.JsonException or KeyNotFoundException or InvalidOperationException)
                {throw new PhysicalConnectionException("MM_VM_OBSERVATION_DOCUMENT_REJECTED",resourceOnly:true);}
            }
            else envelope=await response.Content.ReadFromJsonAsync<DevReadEnvelope<T>>(ct)??throw new InvalidOperationException("UNIFIED_DEV_EMPTY_RESPONSE");
            envelope.Identity.Validate(ambiente);if(envelope.Data is null&&!allowNull)throw new InvalidOperationException("UNIFIED_DEV_EMPTY_RESPONSE");
            Connection=new(){Connected=true,Cluster=envelope.Identity.Cluster,ServerPort=envelope.Identity.Port,Database=envelope.Identity.Database,
                // O AMBIENTE DA FRASE E DERIVADO, e nao "DEV" cravado.
                //
                // Ate 27/11/2026 esta linha dizia "Leitura unificada DEV validada pela API
                // privada" em QUALQUER janela - e foi assim que ela apareceu no desktop do QAS110,
                // no mesmo retrato em que a linha de baixo mostrava fugates_qas110 e
                // fugates_qas110_read_app. Ninguem seria enganado por muito tempo, porque o banco
                // real esta logo abaixo; mas e a mesma familia do titulo que dizia DEV110 em
                // janela de QAS (ver AmbienteDesktop) e do rotulo de EnvironmentDisplay, as duas
                // ja corrigidas pelo mesmo motivo: frase que afirma o ambiente errado com
                // confianca custa mais do que frase que nao diz ambiente nenhum.
                Role=envelope.Identity.Role,LastSuccessUtc=envelope.Identity.CapturedUtc,PilotOnly=false,Message="Leitura unificada "+ambiente.Nome+" validada pela API privada."};
            ConnectionChanged?.Invoke();return envelope.Data;
        }
        catch(Exception error) when(!ct.IsCancellationRequested)
        {
            if(error is PhysicalConnectionException {ResourceOnly:true})throw;
            Connection=Connection.Failure(error is PhysicalConnectionException e?e.Code:error is OperationCanceledException?"READBACK_TIMEOUT":error.Message);
            ConnectionChanged?.Invoke();throw;
        }
    }
}
