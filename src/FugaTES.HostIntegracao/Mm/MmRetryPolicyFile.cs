using FugaTES.Aplicacao.Configuracao;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using FugaTES.Aplicacao.Modelos.Mm;
namespace FugaTES.HostIntegracao.Mm;
public static class MmRetryPolicyFile
{
 public const string PolicyPath="/home/michael/.fugates-mm/config/retry-policy.json";
 public const string RuntimeDirectory="/run/credentials/fugates-mm-purchase-orders.service";
 public const string RuntimePolicyPath=RuntimeDirectory+"/mm-retry-policy";
 public const string DatabasePath="/home/michael/.fugates-mm/config/database.credential.json";
 // OS CAMINHOS DO MM POR AMBIENTE. Os tres campos de uma linha valem JUNTOS, e a linha inteira
 // e um CONTRATO COM O DEPLOY:
 //
 //   O diretorio de runtime tem de ser o nome da UNIDADE SYSTEMD mais ".service", porque quem
 //   cria aquele diretorio e o systemd, a partir do nome da unidade. Um nome diferente aqui faz
 //   o servico subir e recusar a propria politica com MM_RETRY_RUNTIME_SCOPE_REJECTED - erro que
 //   aponta para permissao e nao para o nome.
 //
 //   O do QAS120 e "fugates-mm-qas-purchase-orders", SEM o numero: a unidade nasceu quando havia
 //   um ambiente de qualidade so. A do QAS130 leva o numero. A assimetria e conhecida; renomear a
 //   do QAS120 pararia um servico que esta no ar.
 //
 // Era um ternario encadeado com dois ambientes. Com tres, o par de caminhos de um ambiente
 // precisava ficar LADO A LADO - eles tem de concordar entre si e com o instalador.
 // A quarta coluna e o JSON DE RUNTIME que o Program.cs carrega na configuracao.
 //
 // Ate 09/11/2026 ela era um TERNARIO no Program.cs: DEV110 lia /etc/fugates/mm/runtime.json e
 // "qualquer outro" lia /etc/fugates/qas120/mm-runtime.json. Com dois ambientes isso funcionava;
 // com o QAS130 o "qualquer outro" passou a incluir ELE, e o motor do QAS130 leria a
 // configuracao do QAS120 - banco, papel e diretorio de estado do ambiente errado.
 //
 // E seria SILENCIOSO pelo mesmo motivo que o proprio comentario de la ja explicava: esse
 // AddJsonFile entra DEPOIS das variaveis de ambiente, e a ultima fonte vence. A unidade do
 // QAS130 declararia o banco certo em Environment= e gravaria no do QAS120, com credencial
 // valida e sem erro nenhum.
 // A QUINTA COLUNA e o DIRETORIO DE OBSERVACAO do MM: onde o motor deixa o retrato que a API
 // privada de leitura serve. Ela entrou em 09/11/2026 pelo mesmo motivo da quarta.
 //
 // No DevUnifiedReadApi isso era um TERNARIO: DEV110 aceitava /var/lib/fugates-mm e "qualquer
 // outro" aceitava /var/lib/fugates-mm-qas. A API de leitura do QAS130 recebeu o diretorio dela
 // (-qas130), o ternario esperava o do QAS120, e o servico entrou em laco de core-dump com
 // MM_VM_OBSERVATION_DIRECTORY_REJECTED - erro que fala de diretorio recusado sem dizer que o
 // esperado era o de OUTRO ambiente.
 //
 // Aqui o "senao" nao existe: ambiente fora da tabela recusa pelo nome, com
 // MM_RETRY_ENVIRONMENT_REJECTED.
 //
 // O do QAS120 e "-qas", SEM numero, porque segue o SUF_UNIDADE da unidade dele - a mesma
 // assimetria das outras colunas, e pela mesma razao.
 static readonly (AmbienteBanco Ambiente,string Runtime,string Politica,string ConfigJson,string Observacao)[] Caminhos=
 [
  (AmbientesBanco.Dev110,RuntimeDirectory,PolicyPath,"/etc/fugates/mm/runtime.json","/var/lib/fugates-mm"),
  (AmbientesBanco.Qas120,"/run/credentials/fugates-mm-qas-purchase-orders.service","/home/michael/.fugates-mm-qas/config/retry-policy.json","/etc/fugates/qas120/mm-runtime.json","/var/lib/fugates-mm-qas"),
  (AmbientesBanco.Qas130,"/run/credentials/fugates-mm-qas130-purchase-orders.service","/home/michael/.fugates-mm-qas130/config/retry-policy.json","/etc/fugates/qas130/mm-runtime.json","/var/lib/fugates-mm-qas130"),
  (AmbientesBanco.Qas110,"/run/credentials/fugates-mm-qas110-purchase-orders.service","/home/michael/.fugates-mm-qas110/config/retry-policy.json","/etc/fugates/qas110/mm-runtime.json","/var/lib/fugates-mm-qas110"),
  // Producao, 07/12/2026. O sufixo e "-prd", seguindo o nome do ambiente, como nos tres de QAS.
  (AmbientesBanco.Prd,"/run/credentials/fugates-mm-prd-purchase-orders.service","/home/michael/.fugates-mm-prd/config/retry-policy.json","/etc/fugates/prd/mm-runtime.json","/var/lib/fugates-mm-prd"),
 ];
 static (AmbienteBanco Ambiente,string Runtime,string Politica,string ConfigJson,string Observacao) Caminho(AmbienteBanco ambiente)
  =>Array.Find(Caminhos,c=>c.Ambiente==ambiente) is {Ambiente:not null} achado?achado
    :throw new InvalidOperationException("MM_RETRY_ENVIRONMENT_REJECTED");
 public static string RuntimeDirectoryFor(AmbienteBanco ambiente)=>Caminho(ambiente).Runtime;
 public static string PolicyPathFor(AmbienteBanco ambiente)=>Caminho(ambiente).Politica;
 public static string ConfigPathFor(AmbienteBanco ambiente)=>Caminho(ambiente).ConfigJson;
 /// <summary>O diretorio de observacao do MM deste ambiente - o unico que a leitura dele aceita.</summary>
 public static string ObservationDirectoryFor(AmbienteBanco ambiente)=>Caminho(ambiente).Observacao;
 public static string DatabasePathFor(AmbienteBanco ambiente)=>Path.Combine(Path.GetDirectoryName(PolicyPathFor(ambiente))!,"database.credential.json");
 [DllImport("libc")]static extern uint geteuid();
 public static MmRetryOptions ReadPolicy(string path,AmbienteBanco? ambiente=null)
 {
  ambiente??=AmbientesBanco.Dev110;
  if(path!=PolicyPathFor(ambiente)&&path!=RuntimeDirectoryFor(ambiente)+"/mm-retry-policy")throw new InvalidOperationException("MM_RETRY_POLICY_REFERENCE_REJECTED");
  var policy=JsonSerializer.Deserialize<MmRetryOptions>(Read(path,65536,ambiente),new JsonSerializerOptions(JsonSerializerDefaults.Web){UnmappedMemberHandling=JsonUnmappedMemberHandling.Disallow})??throw new InvalidOperationException("MM_RETRY_POLICY_INVALID");policy.Validate();return policy;
 }
 public static byte[] ReadDatabase(AmbienteBanco? ambiente=null)=>Read(DatabasePathFor(ambiente??AmbientesBanco.Dev110),16384,ambiente??AmbientesBanco.Dev110);
 public static bool ApprovedRuntimeScope(string path,string? credentialsDirectory,UnixFileMode file,UnixFileMode directory,bool links,params AmbienteBanco[] aceitos)
  =>!links&&(aceitos.Length==0?new[]{AmbientesBanco.Dev110}:aceitos).Any(a=>path==RuntimeDirectoryFor(a)+"/mm-retry-policy"&&credentialsDirectory==RuntimeDirectoryFor(a))
   &&(file==UnixFileMode.UserRead||file==(UnixFileMode.UserRead|UnixFileMode.GroupRead))
   &&(directory==(UnixFileMode.UserRead|UnixFileMode.UserExecute)||directory==(UnixFileMode.UserRead|UnixFileMode.UserExecute|UnixFileMode.GroupRead|UnixFileMode.GroupExecute));
 static byte[] Read(string path,int limit,AmbienteBanco ambiente)
 {
  if(!OperatingSystem.IsLinux()||!MaquinasAprovadas.EhMaquinaDe(ambiente,Environment.MachineName)||!Path.IsPathFullyQualified(path))throw new InvalidOperationException("MM_RETRY_PRIVATE_HOST_REQUIRED");
  var file=new FileInfo(path);if(!file.Exists||file.Length is <=0||file.Length>limit)throw new InvalidOperationException("MM_RETRY_PRIVATE_FILE_INVALID");
  var directory=RuntimeDirectoryFor(ambiente);var runtime=path==directory+"/mm-retry-policy";
  if(runtime&&!ApprovedRuntimeScope(path,Environment.GetEnvironmentVariable("CREDENTIALS_DIRECTORY"),File.GetUnixFileMode(path),File.GetUnixFileMode(directory),file.LinkTarget is not null||(file.Attributes&FileAttributes.ReparsePoint)!=0,ambiente))throw new InvalidOperationException("MM_RETRY_RUNTIME_SCOPE_REJECTED");
  var uid=geteuid();
  for(FileSystemInfo? n=file;n is not null;n=n is FileInfo f?f.Directory:((DirectoryInfo)n).Parent)
  {
   if(n.LinkTarget is not null||(n.Attributes&FileAttributes.ReparsePoint)!=0)throw new InvalidOperationException("MM_RETRY_PRIVATE_LINK_REJECTED");
   var mode=File.GetUnixFileMode(n.FullName);var forbidden=UnixFileMode.GroupWrite|UnixFileMode.OtherWrite;
   if(n==file)forbidden|=(runtime?0:UnixFileMode.GroupRead)|UnixFileMode.OtherRead|UnixFileMode.GroupExecute|UnixFileMode.OtherExecute|UnixFileMode.UserExecute|UnixFileMode.SetUser|UnixFileMode.SetGroup|UnixFileMode.StickyBit;
   if((mode&forbidden)!=0)throw new InvalidOperationException("MM_RETRY_PRIVATE_MODE_REJECTED");
   using var p=new Process{StartInfo=new("/usr/bin/stat"){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true}};
   p.StartInfo.ArgumentList.Add("--format=%u");p.StartInfo.ArgumentList.Add("--");p.StartInfo.ArgumentList.Add(n.FullName);p.Start();var value=p.StandardOutput.ReadToEnd().Trim();
   if(!p.WaitForExit(5000)||p.ExitCode!=0||!uint.TryParse(value,out var owner)||owner!=0&&owner!=uid)throw new InvalidOperationException("MM_RETRY_PRIVATE_OWNER_REJECTED");
  }
  return File.ReadAllBytes(path);
 }
}
