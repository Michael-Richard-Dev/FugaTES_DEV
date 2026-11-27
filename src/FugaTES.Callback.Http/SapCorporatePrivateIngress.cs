using System.Net;
using System.Net.Sockets;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.HostIntegracao;
using FugaTES.Persistencia.MotorIntegracao;
using Microsoft.AspNetCore.Http.Features;
using Npgsql;
namespace FugaTES.Callback.Http;

// Operator-approved DEV network admission, deliberately scoped to the QAS private ingress.
// This is a trusted-host/network boundary, not a cryptographic identity assertion about SAP.
// Nginx must enforce the SAP source ACL, overwrite origin headers and expose no generic proxy.
public static class SapCorporatePrivateIngress
{
 public const string SecurityMode="CorporatePrivateIngress";
 const string Prefix="SapInbound:PrivateIngress:";
 public static bool Selected(IConfiguration c)=>c["SapContractInbound:SecurityMode"]==SecurityMode;
 public static void ValidateConfiguration(IConfiguration c)
 {if(!TryBinding(c,out _,out _))throw new InvalidOperationException("SAP_PRIVATE_INGRESS_CONFIGURATION_REQUIRED");}
 static bool Disabled(IConfiguration c,string key)=>c[key] is null||bool.TryParse(c[key],out var value)&&!value;
 // The approved port is an OUTPUT of the binding, not a literal in this file. It used to be
 // written twice here - once against the profile and once against the live connection - plus a
 // third time in ToledoCallbackAdmission. Since 09/11/2026 it comes from
 // IngressosPrivadosReceptor, so the profile check and the connection check cannot disagree.
 static bool TryBinding(IConfiguration c,out HashSet<IPAddress> sources,out int port)
 {
  sources=[];port=0;
  try
  {
   // The SAP pair selects the process database; the ingress environment/port is one tuple.
   // Approved for the QAS environments only: this inbound never serves DEV110, which is why the
   // environments are named here even though the port comes from the shared list.
   var bank=AcmEnvironmentBinding.Banco(c);
   if(!Selected(c)||bank!=AmbientesBanco.Qas120&&bank!=AmbientesBanco.Qas130&&bank!=AmbientesBanco.Qas110||
      IngressosPrivadosReceptor.PorAmbiente(bank) is not {} ingress||
      c[Prefix+"Environment"]!=bank.Nome||
      c[Prefix+"ListenerPort"]!=ingress.Porta.ToString(System.Globalization.CultureInfo.InvariantCulture)||
      !bool.TryParse(c["SapContractInbound:ProductiveEnabled"],out var productive)||!productive)return false;
   foreach(var key in new[]{"SapContractInbound:OfflineEnabled","SapContractInbound:AutomaticProcessingEnabled","MotorIntegracao:AcmInboundWindow:Enabled",
    "FUGATES_INTEGRATION_WORKER_ENABLED","INC005_WORKER_ENABLED","AcmR57:Enabled","AcmR57:Normal:Enabled"})if(!Disabled(c,key))return false;
   var reference=c[Prefix+"ApprovalReference"];
   if(string.IsNullOrWhiteSpace(reference)||reference!=reference.Trim()||reference.Length>160||reference.Any(char.IsControl)||
      reference.Contains("PREENCHER",StringComparison.OrdinalIgnoreCase))return false;
   var metadata=new NpgsqlConnectionStringBuilder(c.GetConnectionString(NpgsqlDataSourceFactory.ConnectionStringName));
   if(AmbientesBanco.Por(metadata.Database,metadata.Username,bank)!=bank||metadata.Username!=bank.PapelAcm&&metadata.Username!=bank.PapelSapInbound||
      metadata.Port!=5433||metadata.Host is not("127.0.0.1" or "localhost")||metadata.SearchPath!="fugates"||metadata.Enlist||
      !NpgsqlDataSourceFactory.HasExplicitAcmPassfile(metadata)||!string.IsNullOrEmpty(c["PGPASSWORD"]))return false;
   var values=c.GetSection(Prefix+"AllowedSourceAddresses").GetChildren().Select(x=>x.Value).ToArray();
   if(values.Length is <1 or >16)return false;
   foreach(var value in values)
   {
    if(!IPAddress.TryParse(value,out var ip)||ip.AddressFamily!=AddressFamily.InterNetwork||ip.ToString()!=value||
       IPAddress.IsLoopback(ip)||ip.Equals(IPAddress.Any)||ip.Equals(IPAddress.Broadcast)||!sources.Add(ip))return false;
   }
   // Only on the success path: a caller that ignores the return value must not read a port.
   port=ingress.Porta;
   return true;
  }
  catch(Exception e) when(e is ArgumentException or InvalidOperationException or FormatException){return false;}
 }
 public static int? DenialStatus(HttpContext c)
 {
  var configuration=c.RequestServices.GetRequiredService<IConfiguration>();
  if(!TryBinding(configuration,out var sources,out var port))return StatusCodes.Status503ServiceUnavailable;
  var connection=c.Connection;var request=c.Request;
  if(connection.RemoteIpAddress is not{} peer||!IPAddress.IsLoopback(peer)||connection.LocalIpAddress is not{} local||!IPAddress.IsLoopback(local)||
     connection.LocalPort!=port||request.Scheme!="http"||request.Method!="POST"||request.Path!=SapContractInboundEndpoint.Route||
     request.PathBase.HasValue||request.QueryString.HasValue||
     c.Features.Get<IHttpRequestFeature>()?.RawTarget!=SapContractInboundEndpoint.Route||
     request.Headers.Authorization.Count!=0||request.Headers["X-Real-IP"].Count!=1||request.Headers["X-Forwarded-For"].Count!=1||
     request.Headers["X-Forwarded-Proto"].Count!=1||request.Headers["X-Forwarded-Proto"][0]!="http")return StatusCodes.Status403Forbidden;
  var source=request.Headers["X-Real-IP"][0];
  if(!IPAddress.TryParse(source,out var address)||address.ToString()!=source||!sources.Contains(address)||request.Headers["X-Forwarded-For"][0]!=source)
   return StatusCodes.Status403Forbidden;
  return null;
 }
 public static bool PlantAllowed(string? centro)=>centro is "3011" or "3008";
}
