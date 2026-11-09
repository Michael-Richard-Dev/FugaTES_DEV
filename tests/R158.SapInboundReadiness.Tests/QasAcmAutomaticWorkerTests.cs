using System.Text.Json;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Contratos.Mvp;
using FugaTES.Aplicacao.Servicos.Mvp;
using FugaTES.HostIntegracao;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Npgsql;
namespace FugaTES.Testes;
public sealed class QasAcmAutomaticWorkerTests
{
 static Dictionary<string,string?> Values(bool active=false,[System.Runtime.CompilerServices.CallerFilePath] string source="")
 {
  var path=Environment.GetEnvironmentVariable("QAS_ACM_RELEASE_PROFILE")??Path.Combine(Path.GetDirectoryName(source)!,"Fixtures","qas-acm-automatic-profile.json");
  using var json=JsonDocument.Parse(File.ReadAllText(path));
  var d=json.RootElement.GetProperty("settings").EnumerateObject().ToDictionary(x=>x.Name,x=>(string?)x.Value.GetString());
  d["ConnectionStrings:FugaTES"]=new NpgsqlConnectionStringBuilder{Host="127.0.0.1",Port=5433,Database=AmbientesBanco.Qas120.Banco,Username=AmbientesBanco.Qas120.PapelAcm,SearchPath="fugates",Enlist=false,Passfile="/SYNTHETIC-NOT-ACCESSED/passfile"}.ConnectionString;
  d["Guardian:Email"]="synthetic@example.invalid";d["Guardian:Password"]="OFFLINE-NEVER-SENT";d["Guardian:Signature"]="OFFLINE-NEVER-SENT";
  if(active){d["FUGATES_INTEGRATION_WORKER_ENABLED"]="true";d["AcmR57:Normal:ExecutionAuthorized"]="true";d["AcmR57:Normal:CallbackApproved"]="true";d["AcmR57:Normal:CallbackBinding:SourceAllowlistVerified"]="true";d["AcmR57:Normal:CallbackBinding:PreCadastroReturnRouteBindingVerified"]="true";d["AcmR57:Normal:CallbackEvidence"]="SYNTHETIC-OFFLINE-ROUTE-PROOF";d["AcmR57:Normal:CallbackBinding:EvidenceReference"]="SYNTHETIC-OFFLINE-ROUTE-PROOF";}
  return d;
 }
 static IConfigurationRoot Config(Dictionary<string,string?> d)=>new ConfigurationBuilder().AddInMemoryCollection(d).Build();
 static ServiceProvider Provider(Dictionary<string,string?> d)
 {var cfg=Config(d);var s=new ServiceCollection().AddSingleton<IConfiguration>(cfg);HostIntegracaoComposition.ConfigurarServicos(s,cfg);return s.BuildServiceProvider();}
 [Fact] public void Prepared_profile_is_inert_and_uses_QAS_pairs_and_callback()
 {
  var d=Values();var c=Config(d);Assert.Equal(AmbientesBanco.Qas120,AcmEnvironmentBinding.Banco(c));
  Assert.Equal("false",d["FUGATES_INTEGRATION_WORKER_ENABLED"]);Assert.Equal("false",d["AcmR57:Normal:ExecutionAuthorized"]);
  Assert.Equal(AcmR104CallbackPolicy.InternalHmlUrlQas,d["AcmR57:Normal:CallbackUrl"]);
  using var sp=Provider(d);Assert.Empty(sp.GetServices<IHostedService>());
 }
 [Fact] public void Approved_activation_has_one_existing_worker_and_exact_QAS_datasource()
 {
  using var sp=Provider(Values(true));var worker=Assert.Single(sp.GetServices<IHostedService>());Assert.IsType<HospedagemIntegracaoWorker>(worker);
  var c=new NpgsqlConnectionStringBuilder(sp.GetRequiredService<NpgsqlDataSource>().ConnectionString);
  Assert.Equal(AmbientesBanco.Qas120,AmbientesBanco.Por(c.Database,c.Username));Assert.Null(c.Password);
  Assert.Equal(5433,c.Port);Assert.Equal("fugates",c.SearchPath);Assert.False(c.Enlist);
  using var scope=sp.CreateScope();Assert.IsType<AcmR57NormalPreparation>(scope.ServiceProvider.GetRequiredService<IAcmR57Preparacao>());
 }
 [Theory][InlineData("database")][InlineData("role")][InlineData("port")][InlineData("schema")][InlineData("passfile")]
 public void Crossed_or_unprotected_database_is_rejected_before_any_connection(string what)
 {
  var d=Values(true);var cs=new NpgsqlConnectionStringBuilder(d["ConnectionStrings:FugaTES"]);
  switch(what){case "database":cs.Database=AmbientesBanco.Dev110.Banco;break;case "role":cs.Username=AmbientesBanco.Dev110.PapelAcm;break;case "port":cs.Port=5434;break;case "schema":cs.SearchPath="public";break;case "passfile":cs.Passfile="";break;}
  d["ConnectionStrings:FugaTES"]=cs.ConnectionString;using var sp=Provider(d);Assert.Throws<InvalidOperationException>(()=>sp.GetRequiredService<NpgsqlDataSource>());
 }
 [Theory][InlineData("origin")][InlineData("client")]
 public void Crossed_SAP_pair_is_rejected(string what)
 {
  var d=Values(true);d[what=="origin"?"Sap:BaseUrl":"Sap:SapClient"]=what=="origin"?AmbientesSap.Dev110.Origem:AmbientesSap.Dev110.SapClient;
  Assert.Throws<InvalidOperationException>(()=>{using var sp=Provider(d);_=sp.GetRequiredService<NpgsqlDataSource>();});
 }
 [Fact] public void Continuous_scope_includes_existing_QAS_tests_and_new_receipts_without_DEV_cutoff()
 {
  var cfg=Config(Values());var options=cfg.GetSection("MotorIntegracao").Get<MotorIntegracaoOptions>()!;
  Assert.True(options.EhValida());Assert.True(options.UsaAutomaticoAcm);Assert.False(options.UsaJanelaAcm);
  var auto=options.AcmAutomatico;Assert.Equal(new[]{"3011","3008"},auto.CentrosEfetivos);Assert.Null(auto.Item);
  var start=DateTimeOffset.Parse("2026-11-07T14:09:10Z");Assert.Equal(start,auto.RecebidoDesdeUtc);
  Assert.True(auto.RecebimentoNoCorte(start));Assert.True(auto.RecebimentoNoCorte(start.AddDays(10)));Assert.False(auto.RecebimentoNoCorte(start.AddTicks(-1)));Assert.False(auto.RecebimentoNoCorte(null));
 }
 [Fact] public void Actual_host_entrypoint_stays_on_general_ACM_composition()
 {
  var values=Values(true);Assert.Equal("",values["HostIntegracao:Mode"]);
  var builder=Host.CreateApplicationBuilder(new HostApplicationBuilderSettings{DisableDefaults=true,EnvironmentName="Production"});
  builder.Configuration.AddInMemoryCollection(values);HostIntegracaoComposition.Configurar(builder);
  using var host=builder.Build();Assert.IsType<HospedagemIntegracaoWorker>(Assert.Single(host.Services.GetServices<IHostedService>()));
  var source=host.Services.GetRequiredService<NpgsqlDataSource>();Assert.Equal(AmbientesBanco.Qas120.Banco,new NpgsqlConnectionStringBuilder(source.ConnectionString).Database);
 }
 [Fact] public void Dynamic_material_emitter_and_QAS_callback_are_preserved()
 {
  var cfg=Config(Values(true));using var sp=Provider(Values(true));var normal=sp.GetRequiredService<AcmR57NormalOptions>();
  Assert.True(normal.DynamicEmitterValidationEnabled);Assert.True(normal.DynamicMaterialValidationEnabled);Assert.True(normal.CallbackApproved);
  Assert.True(AcmR104CallbackPolicy.Validar(normal.CallbackUrl!,normal.CallbackApproved,normal.CallbackBinding));
  Assert.Equal(AcmR104CallbackPolicy.InternalHmlUrlQas,normal.CallbackBinding!.Url);Assert.Equal("HML",normal.GuardianEnvironment);
  Assert.True(normal.AcmAutomatico.Enabled);Assert.False(normal.AcmInboundWindow.Enabled);Assert.Null(normal.ManualRecoveryScope);
  Assert.True(new AcmR57NormalRuntimeGate(normal).ExigeContratoNovo);
 }
}
