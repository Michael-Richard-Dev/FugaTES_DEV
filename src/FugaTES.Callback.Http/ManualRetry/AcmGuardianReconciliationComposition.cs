using System.Text.Json;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Contratos.Guardian;
using FugaTES.Aplicacao.Servicos.ManualRetry;
using FugaTES.Aplicacao.Servicos.Mvp;
using FugaTES.Integracao.Guardian;
using FugaTES.Persistencia.ManualRetry;
using Npgsql;

namespace FugaTES.Callback.Http.ManualRetry;

public sealed record AcmGuardianReconciliationConfiguration
{
    public string Environment{get;init;}="";
    public AcmR57NormalOptions Normal{get;init;}=new();
    public GuardianHttpOptions Guardian{get;init;}=new();
    public int? ProtocolReadSignatureId{get;init;}
    [System.Text.Json.Serialization.JsonIgnore]
    public int EffectiveProtocolReadSignatureId=>ProtocolReadSignatureId??Normal.DynamicEmitterSignatureId;
    public Dictionary<string,string?>? MappingValues{get;init;}
    public AcmGuardianReconciliationConfiguration BindMappingValues()
    {
        if(MappingValues is null)return this;
        if(MappingValues.Count>512||MappingValues.Keys.Any(k=>!k.StartsWith("AcmR57:Normal:",StringComparison.Ordinal)||
            System.Text.RegularExpressions.Regex.IsMatch(k,"(?i)password|secret|token|credential|email")))
            throw new InvalidOperationException("RECONCILIATION_MAPPING_CONFIGURATION_REJECTED");
        var cfg=new ConfigurationBuilder().AddInMemoryCollection(MappingValues).Build();
        return this with{Normal=cfg.GetSection("AcmR57:Normal").Get<AcmR57NormalOptions>()??new(),MappingValues=null};
    }
    public void Validate(string? declaredEnvironment)
    {
        if(AmbientesBanco.PorNome(Environment) is null||Environment!=(declaredEnvironment??"DEV110")||Normal.Ambiente!=Environment||
            EffectiveProtocolReadSignatureId<=0||
            Normal.DynamicEmitterSignatureId>0&&Normal.DynamicEmitterSignatureId!=EffectiveProtocolReadSignatureId||
            Guardian.BaseUrl?.AbsoluteUri!="https://guardian.cloudprix.com.br/"||
            Guardian.Timeout<=TimeSpan.Zero||Guardian.Timeout>TimeSpan.FromSeconds(20)||Guardian.ContratoSoapEnvironment!="HML"||
            Guardian.ContratoSoapEndpoint?.AbsoluteUri!="http://192.168.17.91/WS_GUARDIAN/WS_GUARDIAN_PLUS.asmx"||
            !Guardian.ContratoSoapInternalHmlHttpApproved)
            throw new InvalidOperationException("RECONCILIATION_ENVIRONMENT_OR_PROFILE_REJECTED");
    }
}
public static class AcmGuardianReconciliationComposition
{
    public static bool Configure(IServiceCollection services,AcmManualRetryCommandProfile profile)
    {
        if(profile.GuardianReconciliationFile is null)return false;
        var settings=JsonSerializer.Deserialize<AcmGuardianReconciliationConfiguration>(
            PrivateCommandFile.Read(profile.GuardianReconciliationFile,131072),AcmManualRetryCommandProfile.Json)
            ??throw new InvalidOperationException("RECONCILIATION_PROFILE_REQUIRED");
        settings=settings.BindMappingValues();settings.Validate(profile.Ambiente);
        services.AddScoped<GuardianReconciliationRuntime>(_=>new(profile,settings));
        services.AddScoped<AcmGuardianReconciliationService>(sp=>
        {
            var r=sp.GetRequiredService<GuardianReconciliationRuntime>();
            return new(new AcmManualRetryPostgreSql(r.Database,r.Environment),r,TimeProvider.System,r.Environment.Nome);
        });
        return true;
    }
    public static NpgsqlConnectionStringBuilder BuildConnection(AmbienteBanco environment,string passfile)=>new()
    {Host="127.0.0.1",Port=5433,Database=environment.Banco,Username=environment.PapelAcm,Passfile=passfile,SearchPath="fugates",
        Enlist=false,IncludeErrorDetail=false,ApplicationName="FugaTES.ACM.GuardianReconciliation",Timeout=5,CommandTimeout=10};
}
public sealed class GuardianReconciliationRuntime:IAcmGuardianReconciliationRead,IAsyncDisposable
{
    public NpgsqlDataSource Database{get;}
    public AmbienteBanco Environment{get;}
    readonly AcmGuardianReconciliationConfiguration settings;
    readonly HttpClient http;readonly GuardianContratoSoapClient soap;readonly GuardianSet26HttpClient rest;
    readonly GuardianTokenClient tokens;
    public GuardianReconciliationRuntime(AcmManualRetryCommandProfile profile,AcmGuardianReconciliationConfiguration settings)
    {
        settings.Validate(profile.Ambiente);this.settings=settings;Environment=AmbientesBanco.PorNome(settings.Environment)!;
        // Reuse the selected motor's legitimate datasource when systemd supplies it. Never infer a different role.
        var inherited=System.Environment.GetEnvironmentVariable("ConnectionStrings__FugaTES");
        var connection=inherited is null?AcmGuardianReconciliationComposition.BuildConnection(Environment,profile.Passfile):new NpgsqlConnectionStringBuilder(inherited);
        if(connection.Host!="127.0.0.1"||connection.Port!=5433||connection.Database!=Environment.Banco||connection.Username!=Environment.PapelAcm)
            throw new InvalidOperationException("RECONCILIATION_DATASOURCE_ENVIRONMENT_REJECTED");
        if(string.IsNullOrWhiteSpace(connection.Password))PrivateCommandFile.ValidateMetadata(connection.Passfile??profile.Passfile,65536);
        connection.ApplicationName="FugaTES.ACM.GuardianReconciliation";connection.IncludeErrorDetail=false;connection.Enlist=false;
        connection.Timeout=5;connection.CommandTimeout=10;
        Database=new NpgsqlDataSourceBuilder(connection.ConnectionString).Build();
        var config=new ConfigurationBuilder().AddInMemoryCollection(AcmManualRetryCommandHost.LerCredenciaisGuardian(profile)
            .Select(p=>new KeyValuePair<string,string?>("Guardian:"+p.Nome,p.Valor))).Build();
        http=new(new GuardianReconciliationTransport(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false,UseProxy=false}))
            {Timeout=TimeSpan.FromSeconds(20)};
        tokens=new(http,settings.Guardian,new GuardianRuntimeCredenciaisProvider(config));
        soap=new(http,settings.Guardian);rest=new(http,settings.Guardian,tokens);
    }
    public async Task<AcmR57NormalContract> PrepareAsync(VersaoContratoSapToledo version,CancellationToken ct)
    {
        var now=DateTimeOffset.UtcNow;
        // Reuse approved mapping rules, scoped to this exact immutable H4. No runtime gate/worker is registered.
        var options=settings.Normal with{Enabled=false,ExecutionAuthorized=false,AcmInboundWindow=new(),AcmAutomatico=new(),
            ManualRecoveryScope=settings.Normal.DynamicEmitterValidationEnabled?new(){IntegrationId=version.IntegracaoId,Contract=version.NumeroContrato,Item=version.Snapshot.Item,
                Version=version.Versao,Fingerprint=version.FingerprintSha256,ReceivedUtc=version.RecebidoEmUtc??default,
                AuthorizationReference="OPERATOR_GUARDIAN_READ_RECONCILIATION",NotBeforeUtc=now,UntilUtc=now.AddMinutes(2)}:null};
        var emitter=new AcmGuardianEmitterResolver(options,new GuardianEmitterReadAdapter(http,settings.Guardian,tokens,options.DynamicEmitterSignatureId),TimeProvider.System);
        var material=new AcmGuardianMaterialResolver(options,new GuardianMaterialReadAdapter(http,settings.Guardian,tokens,options.DynamicEmitterSignatureId),TimeProvider.System);
        var preparation=new AcmR57NormalPreparation(options,emitter,material);
        if(AcmGuardianMaterialResolver.UsesDynamic(options,version))await preparation.ValidarMaterialAsync(version,ct);
        if(AcmGuardianEmitterResolver.UsesDynamic(options,version))await preparation.ValidarEmissorAsync(version,ct);
        return preparation.PrepararContrato(version);
    }
    public Task<ConsultaContratoGuardian> ReadContractAsync(string code,CancellationToken ct)=>soap.ConsultarAsync(code,ct);
    public Task<AcmGuardianProtocolObservation?> ReadProtocolAsync(long id,CancellationToken ct)=>rest.ConsultarProtocoloAcmAsync(id,settings.EffectiveProtocolReadSignatureId,ct);
    public async ValueTask DisposeAsync(){http.Dispose();await Database.DisposeAsync();}
}

// Structural egress guard: even an accidental invocation of an existing create method cannot dispatch it.
public sealed class GuardianReconciliationTransport(HttpMessageHandler inner):DelegatingHandler(inner)
{
    public static bool Allowed(HttpRequestMessage r)
    {
        var u=r.RequestUri;if(u is null||u.UserInfo.Length!=0||u.Fragment.Length!=0)return false;
        if(u.Scheme=="https"&&u.Host=="guardian.cloudprix.com.br"&&u.Port==443)
        {
            if(r.Method==HttpMethod.Post)return u.AbsolutePath=="/api/v2/CreateToken"&&u.Query.Length==0;
            return r.Method==HttpMethod.Get&&System.Text.RegularExpressions.Regex.IsMatch(u.AbsolutePath,
                @"\A/api/(?:v1/Guardian/ProtocoloPreCadastro/[1-9][0-9]*|v0/Guardian/(?:Emissor|Item)/[a-zA-Z0-9._-]+)\z");
        }
        return r.Method==HttpMethod.Post&&u.AbsoluteUri=="http://192.168.17.91/WS_GUARDIAN/WS_GUARDIAN_PLUS.asmx"&&
            r.Headers.TryGetValues("SOAPAction",out var values)&&values.SequenceEqual(new[]{"\"http://toledobrasil.com.br/WS_Guardian/ConsultaContrato\""});
    }
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r,CancellationToken ct)
    {if(!Allowed(r))throw new InvalidOperationException("RECONCILIATION_BUSINESS_WRITE_PROHIBITED");return base.SendAsync(r,ct);}
}
