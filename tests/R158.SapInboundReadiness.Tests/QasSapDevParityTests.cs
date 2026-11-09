using System.Net;
using System.Text;
using System.Text.Json;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.ContratosSapToledo;
using FugaTES.Aplicacao.Servicos.ContratosSapToledo;
using Microsoft.AspNetCore.Http.Features;
using Npgsql;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Callback.Http;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
namespace FugaTES.Testes;
public sealed class QasSapDevParityTests
{
 internal const string Mode="CorporatePrivateIngress";
 internal static Dictionary<string,string?> Values()=>new()
 {
  ["SapContractInbound:ProductiveEnabled"]="true",["SapContractInbound:OfflineEnabled"]="false",
  ["SapContractInbound:AutomaticProcessingEnabled"]="false",["SapContractInbound:SecurityMode"]=Mode,
  ["SapInbound:PrivateIngress:Environment"]="QAS120",["SapInbound:PrivateIngress:ListenerPort"]="18087",
  ["SapInbound:PrivateIngress:ApprovalReference"]="SYNTHETIC_OFFLINE_DEV_PARITY",
  ["SapInbound:PrivateIngress:AllowedSourceAddresses:0"]="10.200.3.77",
  ["Sap:BaseUrl"]=AmbientesSap.Qas120.Origem,["Sap:SapClient"]="120",
  ["ConnectionStrings:FugaTES"]="Host=127.0.0.1;Port=5433;Database=fugates_qas;Username=fugates_qas_acm_app;Search Path=fugates;Enlist=false;Passfile=/SYNTHETIC_NOT_ACCESSED/pgpass",
  ["FUGATES_INTEGRATION_WORKER_ENABLED"]="false",["INC005_WORKER_ENABLED"]="false",
  ["AcmR57:Enabled"]="false",["AcmR57:Normal:Enabled"]="false",
  ["MotorIntegracao:AcmInboundWindow:Enabled"]="false"
 };
 internal static IConfiguration Config(Dictionary<string,string?>? values=null)=>new ConfigurationBuilder().AddInMemoryCollection(values??Values()).Build();
 internal static DefaultHttpContext Request(IServiceProvider sp)
 {
  var c=new DefaultHttpContext{RequestServices=sp};c.Connection.RemoteIpAddress=IPAddress.Loopback;c.Connection.LocalIpAddress=IPAddress.Loopback;c.Connection.LocalPort=18087;
  c.Request.Scheme="http";c.Request.Method="POST";c.Request.Path=SapContractInboundEndpoint.Route;c.Request.ContentType="text/plain";
  c.Request.Headers["X-Real-IP"]="10.200.3.77";c.Request.Headers["X-Forwarded-For"]="10.200.3.77";c.Request.Headers["X-Forwarded-Proto"]="http";
  c.Features.Get<IHttpRequestFeature>()!.RawTarget=SapContractInboundEndpoint.Route;
  c.Response.Body=new MemoryStream();return c;
 }
 [Fact] public void QAS_reception_composes_without_client_basic_and_without_workers()
 {
  var services=new ServiceCollection();Assert.True(SapContractInboundProductiveComposition.ConfigurarServicos(services,Config()));
  Assert.DoesNotContain(services,d=>d.ServiceType==typeof(IHostedService));
 }
 [Fact] public async Task QAS_approved_ingress_reaches_media_validation_without_client_authorization()
 {
  using var sp=new ServiceCollection().AddSingleton<IConfiguration>(Config()).BuildServiceProvider();var c=Request(sp);
  await SapContractInboundEndpoint.HandleDurableAsync(c);Assert.Equal(415,c.Response.StatusCode);
 }

 [Theory][InlineData("DEV110","18087")][InlineData("QAS120","8080")][InlineData("QAS120","18086")][InlineData("QAS120","18087 ")]
 public void Crossed_or_unapproved_ingress_tuple_is_rejected(string environment,string port)
 {var d=Values();d["SapInbound:PrivateIngress:Environment"]=environment;d["SapInbound:PrivateIngress:ListenerPort"]=port;Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 [Theory][InlineData("Sap:BaseUrl","https://vhfufds4ci.sap.fugacouros.com.br:44300")][InlineData("Sap:SapClient","110")]
 public void Crossed_or_other_SAP_environment_is_rejected(string key,string value)
 {var d=Values();d[key]=value;Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 [Theory][InlineData("fugates_dev","fugates_qas_acm_app")][InlineData("fugates_qas","fugates_acm_hml_app")][InlineData("fugates_qas","postgres")][InlineData("fugates_qas","fugates_qas_read_app")][InlineData("fugates_qas","fugates_qas_app")]
 public void Database_and_role_cannot_cross_or_use_readonly_owner_or_legacy_identity(string db,string role)
 {var d=Values();var c=new NpgsqlConnectionStringBuilder(d["ConnectionStrings:FugaTES"]){Database=db,Username=role};d["ConnectionStrings:FugaTES"]=c.ConnectionString;Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 [Theory][InlineData("Port","5432")][InlineData("Port","5434")][InlineData("Host","192.168.17.40")][InlineData("Search Path","public")][InlineData("Enlist","true")][InlineData("Passfile","")][InlineData("Password","SYNTHETIC")]
 public void Existing_database_destination_and_passfile_guards_remain(string key,string value)
 {var d=Values();var c=new NpgsqlConnectionStringBuilder(d["ConnectionStrings:FugaTES"]);c[key]=value;d["ConnectionStrings:FugaTES"]=c.ConnectionString;Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 [Theory][InlineData("FUGATES_INTEGRATION_WORKER_ENABLED")][InlineData("INC005_WORKER_ENABLED")][InlineData("AcmR57:Enabled")][InlineData("AcmR57:Normal:Enabled")][InlineData("SapContractInbound:AutomaticProcessingEnabled")][InlineData("MotorIntegracao:AcmInboundWindow:Enabled")]
 public void Receive_only_profile_cannot_silently_activate_dispatch(string key)
 {var d=Values();d[key]="true";Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 [Theory][InlineData(8080)][InlineData(18085)][InlineData(18086)][InlineData(18764)]
 public async Task Configured_QAS_port_does_not_replace_real_connection_port(int port)
 {using var sp=new ServiceCollection().AddSingleton<IConfiguration>(Config()).BuildServiceProvider();var c=Request(sp);c.Connection.LocalPort=port;await SapContractInboundEndpoint.HandleDurableAsync(c);Assert.Equal(403,c.Response.StatusCode);}
 [Theory][InlineData("peer")][InlineData("local")][InlineData("source")][InlineData("source-missing")][InlineData("forwarded")][InlineData("proto")][InlineData("raw")][InlineData("query")][InlineData("authorization")]
 public async Task Forged_or_missing_origin_metadata_never_admits_an_external_or_wrong_ingress(string part)
 {
  using var sp=new ServiceCollection().AddSingleton<IConfiguration>(Config()).BuildServiceProvider();var c=Request(sp);
  switch(part){case "peer":c.Connection.RemoteIpAddress=IPAddress.Parse("198.51.100.9");break;case "local":c.Connection.LocalIpAddress=IPAddress.Any;break;case "source":c.Request.Headers["X-Real-IP"]="198.51.100.9";c.Request.Headers["X-Forwarded-For"]="198.51.100.9";break;case "source-missing":c.Request.Headers.Remove("X-Real-IP");break;case "forwarded":c.Request.Headers["X-Forwarded-For"]="10.200.3.77, 127.0.0.1";break;case "proto":c.Request.Headers["X-Forwarded-Proto"]="https";break;case "raw":c.Features.Get<IHttpRequestFeature>()!.RawTarget="/other";break;case "query":c.Request.QueryString=new("?x=1");break;case "authorization":c.Request.Headers.Authorization="Basic SYNTHETIC";break;}
  await SapContractInboundEndpoint.HandleDurableAsync(c);Assert.Equal(403,c.Response.StatusCode);
 }
 [Fact] public async Task Basic_mode_does_not_inherit_network_admission_or_keyless_fallback()
 {var d=Values();d["SapContractInbound:SecurityMode"]="LoopbackOnly";using var sp=new ServiceCollection().AddSingleton<IConfiguration>(Config(d)).BuildServiceProvider();var c=Request(sp);await SapContractInboundEndpoint.HandleDurableAsync(c);Assert.Equal(401,c.Response.StatusCode);Assert.Throws<InvalidOperationException>(()=>SapContractInboundProductiveComposition.ConfigurarServicos(new ServiceCollection(),Config(d)));}
 static ServiceProvider Provider(Store store)=>new ServiceCollection().AddSingleton<IConfiguration>(Config()).AddSingleton<IContratoSapToledoVersaoStore>(store).AddSingleton<ContratoSapToledoCanonicalizer>().AddScoped<AceitarContratoSapToledoDuravelCasoDeUso>().BuildServiceProvider();
 static DefaultHttpContext Document(IServiceProvider sp,string center="3011")
 {var c=Request(sp);c.Request.ContentType="application/json";c.Request.Body=new MemoryStream(Encoding.UTF8.GetBytes("{\"Contrato\":[{\"NumeroContrato\":\"SYNTHETIC-QAS-ONLY\",\"Centro\":\""+center+"\",\"Material\":\"7000000\"}]}"));return c;}
 [Theory][InlineData("3011")][InlineData("3008")]
 public async Task Both_approved_plants_preserve_idempotent_H4_receipt(string center)
 {var store=new Store();using var sp=Provider(store);var first=Document(sp,center);await SapContractInboundEndpoint.HandleDurableAsync(first);Assert.Equal(201,first.Response.StatusCode);var replay=Document(sp,center);await SapContractInboundEndpoint.HandleDurableAsync(replay);Assert.Equal(201,replay.Response.StatusCode);Assert.Single(store.Versions);replay.Response.Body.Position=0;using var body=await JsonDocument.ParseAsync(replay.Response.Body);Assert.True(body.RootElement.GetProperty("reentrega").GetBoolean());}
 [Fact] public async Task Nonapproved_plant_does_not_reach_persistence()
 {var store=new Store();using var sp=Provider(store);var c=Document(sp,"3020");await SapContractInboundEndpoint.HandleDurableAsync(c);Assert.Equal(422,c.Response.StatusCode);Assert.Empty(store.Versions);}
 [Fact] public async Task ACK_waits_for_commit_and_commit_failure_never_returns_success()
 {
  var store=new Store{Commit=new(TaskCreationOptions.RunContinuationsAsynchronously)};using var sp=Provider(store);var c=Document(sp);var pending=SapContractInboundEndpoint.HandleDurableAsync(c);Assert.False(pending.IsCompleted);Assert.Equal(0,c.Response.Body.Length);store.Commit.SetResult(true);await pending;Assert.Equal(201,c.Response.StatusCode);Assert.Single(store.Versions);
  var failed=new Store{Fail=true};using var failedSp=Provider(failed);var f=Document(failedSp);await SapContractInboundEndpoint.HandleDurableAsync(f);Assert.Equal(500,f.Response.StatusCode);Assert.Empty(failed.Versions);
 }
 sealed class Store:IContratoSapToledoVersaoStore
 {
  public List<VersaoContratoSapToledo> Versions=[];public bool Fail;public TaskCompletionSource<bool>? Commit;
  public async Task<VersaoContratoSapToledo> RegistrarOuObterAsync(ContratoSapToledoSnapshot snapshot,string fingerprint,string json,string correlation,CancellationToken ct)
  {if(Commit is not null)await Commit.Task.WaitAsync(ct);if(Fail)throw new InvalidOperationException("SYNTHETIC_COMMIT_FAILURE");var old=Versions.SingleOrDefault(v=>v.FingerprintSha256==fingerprint);if(old is not null)return old with{Resultado=ResultadoRegistroVersaoContrato.JaExistente};var v=new VersaoContratoSapToledo(ResultadoRegistroVersaoContrato.Criada,snapshot.NumeroContrato,Versions.Count+1,fingerprint,Guid.NewGuid(),snapshot);Versions.Add(v);return v;}
  public Task<VersaoContratoSapToledo?> ObterPorIntegracaoIdAsync(Guid id,CancellationToken ct)=>Task.FromResult(Versions.SingleOrDefault(v=>v.IntegracaoId==id));
  public Task<bool> TemPredecessorNaoTerminalAsync(string n,long v,CancellationToken ct)=>Task.FromResult(false);
 }
}
