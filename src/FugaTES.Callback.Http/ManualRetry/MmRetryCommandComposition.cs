using FugaTES.Aplicacao.Configuracao;
using System.Text.Json;
using FugaTES.Aplicacao.Contratos.Mm;
using FugaTES.Aplicacao.Modelos.Mm;
using FugaTES.Aplicacao.Servicos.Mm;
using FugaTES.HostIntegracao.Mm;
using FugaTES.Integracao.Guardian;
using FugaTES.Persistencia.Mm;
using Npgsql;
namespace FugaTES.Callback.Http.ManualRetry;
public static class MmRetryCommandComposition
{
 public static bool Configure(IServiceCollection services,AcmManualRetryCommandProfile commandProfile)
 {
  var policyFile=Environment.GetEnvironmentVariable("FUGATES_MM_RETRY_POLICY_FILE");if(policyFile is null)return false;
  var ambiente=AcmManualRetryCommandHost.ReadEnvironment(commandProfile);
  var options=MmRetryPolicyFile.ReadPolicy(policyFile,ambiente);if(!options.Enabled)return false;
  if(options.OperatorSid!=commandProfile.OperatorSid)throw new InvalidOperationException("MM_RETRY_OPERATOR_BINDING_REJECTED");
  services.AddSingleton<MmRetryCommandRuntime>(_=>new(commandProfile,options,ambiente));
  services.AddSingleton<IMmRetryStore>(sp=>new MmRetryPostgreSqlStore(sp.GetRequiredService<MmRetryCommandRuntime>().Database,ambiente));
  // O DIRETORIO DO SNAPSHOT VEM DA TABELA. Era a QUARTA copia do mesmo ternario
  // DEV110-ou-senao, encontrada em 10/11/2026 varrendo o fonte depois de a terceira custar tres
  // ciclos do operador. No QAS130 o "senao" entregaria o snapshot DO QAS120, e o estrago aqui e
  // particular: este e o caminho do botao Reenviar, que mostra ao operador o retrato do MM antes
  // de ele decidir. Ele decidiria sobre o retrato do ambiente errado, com dado valido na tela.
  services.AddScoped(sp=>new MmRetryService(sp.GetRequiredService<IMmRetryStore>(),async ct=>(await new MmSnapshotReadSource(MmRetryPolicyFile.ObservationDirectoryFor(ambiente),AmbientesSap.Aprovados.Single(a=>a.Nome==ambiente.Nome)).ReadAsync(ct)).Snapshot,sp.GetRequiredService<MmRetryCommandRuntime>().Gate,options,TimeProvider.System));
  // A CONCILIACAO VAI JUNTO DO REENVIO, por decisao do operador em 01/12/2026 - e a consequencia
  // esta nas linhas acima: se o "enabled" da politica for false, este Configure ja retornou
  // false, e nem o reenvio nem a conciliacao existem naquele ambiente. Nos tres QAS o enabled
  // esta false de proposito desde 30/11/2026, porque true exige os atestados do operador.
  //
  // O REGISTRO E O MESMO BANCO E O MESMO PAPEL do reenvio - vem do MmRetryCommandRuntime, que
  // valida o par (banco, papel) antes de abrir conexao. E a leitura de protocolo usa o MESMO
  // token do portao de masterdata, por um transporte que so consegue fazer aquele GET.
  services.AddScoped<IRegistroProtocolosMm>(sp=>new RegistroProtocolosMmPostgreSql(sp.GetRequiredService<MmRetryCommandRuntime>().Database,ambiente));
  services.AddScoped(sp=>new ConciliacaoProtocoloMm(sp.GetRequiredService<IRegistroProtocolosMm>(),
      sp.GetRequiredService<MmRetryCommandRuntime>().LeituraProtocolo,ambiente.Nome));
  return true;
 }
}
// A distinct wrapper deliberately does NOT replace the shared ACM NpgsqlDataSource registration.
public sealed class MmRetryCommandRuntime:IAsyncDisposable
{
 public NpgsqlDataSource Database{get;}
 public IMmMasterdataGate Gate{get;}
 readonly HttpClient auth;readonly GuardianEmitterReadTransport emitters;readonly GuardianMaterialReadTransport materials;
 readonly GuardianLeituraProtocoloMmAdapter.SomenteLeitura protocolos;
 /// <summary>A leitura de protocolo por id, para a conciliacao. Mesmo token e mesmas opcoes do portao.</summary>
 public ILeituraProtocoloMmGuardian LeituraProtocolo{get;}
 public MmRetryCommandRuntime(AcmManualRetryCommandProfile profile,MmRetryOptions options,AmbienteBanco? ambiente=null)
 {
  ambiente??=AmbientesBanco.Dev110;
  using var db=JsonDocument.Parse(MmRetryPolicyFile.ReadDatabase(ambiente));var d=db.RootElement;
  var cs=BuildConnection(d,ambiente);
  Database=new NpgsqlDataSourceBuilder(cs.ConnectionString).Build();
  var config=new ConfigurationBuilder().AddInMemoryCollection(AcmManualRetryCommandHost.LerCredenciaisGuardian(profile).Select(x=>new KeyValuePair<string,string?>("Guardian:"+x.Nome,x.Valor))).Build();
  var guardian=new GuardianHttpOptions{BaseUrl=new("https://guardian.cloudprix.com.br"),Timeout=TimeSpan.FromSeconds(20)};
  auth=new(new TokenOnly(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false,UseProxy=false})){Timeout=TimeSpan.FromSeconds(6)};
  var token=new GuardianTokenClient(auth,guardian,new GuardianRuntimeCredenciaisProvider(config));emitters=new();materials=new();protocolos=new();
  LeituraProtocolo=new GuardianLeituraProtocoloMmAdapter(protocolos.Client,guardian,token,options.GuardianSignatureId);
  Gate=new MmMasterdataGate(new GuardianEmitterReadAdapter(emitters.Client,guardian,token,options.GuardianSignatureId),new GuardianMaterialReadAdapter(materials.Client,guardian,token,options.GuardianSignatureId),options.GuardianSignatureId);
 }
 public static NpgsqlConnectionStringBuilder BuildConnection(JsonElement d,AmbienteBanco ambiente)
 {
  if(AmbientesBanco.Por(d.GetProperty("database").GetString(),d.GetProperty("username").GetString(),ambiente)!=ambiente||d.GetProperty("username").GetString()!=ambiente.PapelMm||d.GetProperty("port").GetInt32()!=5433)throw new InvalidOperationException("MM_RETRY_DATABASE_SCOPE_REJECTED");
  if(!d.TryGetProperty("password",out var password)||password.ValueKind!=JsonValueKind.String||string.IsNullOrWhiteSpace(password.GetString())||password.GetString()!.Any(char.IsControl))throw new InvalidOperationException("MM_RETRY_DATABASE_PROVIDER_INVALID");
  return new NpgsqlConnectionStringBuilder{Host="127.0.0.1",Port=5433,Database=ambiente.Banco,SearchPath="fugates",Username=ambiente.PapelMm,Password=password.GetString(),IncludeErrorDetail=false,ApplicationName="FugaTES.MM.Retry.Command",Timeout=5,CommandTimeout=8};
 }
 public async ValueTask DisposeAsync(){auth.Dispose();emitters.Dispose();materials.Dispose();protocolos.Dispose();await Database.DisposeAsync();}
 sealed class TokenOnly(HttpMessageHandler inner):DelegatingHandler(inner)
 {protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r,CancellationToken ct){if(r.Method!=HttpMethod.Post||r.RequestUri?.AbsoluteUri!="https://guardian.cloudprix.com.br/api/v2/CreateToken")throw new InvalidOperationException("MM_RETRY_TOKEN_ROUTE_REJECTED");return base.SendAsync(r,ct);}}
}
