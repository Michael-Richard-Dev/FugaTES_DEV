using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Modelos.Mm;
using FugaTES.Aplicacao.Servicos.Mm;
namespace FugaTES.Infraestrutura.Mm;
/// <summary>Allowlisted observation documents. No arbitrary JSON/message crosses the read boundary.</summary>
/// <remarks>
/// <para>
/// CADA RECUSA DIZ QUAL CONDICAO FALHOU (04/12/2026). Ate aqui as mais de trinta condicoes deste
/// guarda lancavam o MESMO codigo sem detalhe, e o journal so mostrava
/// "MM_VM_OBSERVATION_DOCUMENT_REJECTED". Em 02/12/2026 o motor do MM do QAS130 entrou em laco de
/// reinicio recusando o documento, e ao fim de 6178 tentativas em dois dias ninguem sabia por que:
/// nao havia como descobrir sem mudar o codigo ou abrir o banco.
/// </para>
/// <para>
/// Isto e a licao do <c>MmLinuxComposition</c> - "o que falhou, e nao so que falhou", escrita em
/// 06/11/2026 - aplicada ao guarda. Ela tinha sido aplicada so ao worker, que fielmente registra
/// QUAL codigo ocorreu enquanto o guarda tinha um codigo so para trinta causas.
/// </para>
/// <para>
/// O MOTIVO NAO CARREGA DADO, de proposito, e o nome dele e um identificador fixo: o worker so
/// registra mensagem que case com <c>^[A-Z][A-Z0-9_]{3,80}$</c> - ver o catch do MmLinuxWorker -,
/// justamente para que texto cru com cadeia de conexao, caminho de credencial ou resposta do SAP
/// nunca chegue ao journal. Um nome de condicao passa nesse filtro e nao diz nada sobre o
/// documento recusado.
/// </para>
/// <para>
/// O CODIGO DO PROTOCOLO NAO MUDOU. <see cref="Codigo"/> continua sendo o que o
/// <c>DevUnifiedReadApi</c> devolve no campo <c>code</c>, e e nele que o monitor e os testes
/// casam. O motivo viaja apenas na MENSAGEM da excecao, que nao atravessa a fronteira de leitura.
/// </para>
/// </remarks>
public static class MmSnapshotDocumentGuard
{
 /// <summary>O codigo do protocolo. Nao muda: o monitor e o DevUnifiedReadApi casam com ele.</summary>
 public const string Codigo="MM_VM_OBSERVATION_DOCUMENT_REJECTED";

 /// <summary>
 /// O nome de cada condicao. Publicos para que um teste possa percorrer todos e provar que a
 /// mensagem composta ainda passa no filtro do worker - um motivo longo demais seria engolido
 /// em silencio, e voltariamos a ter recusa sem causa.
 /// </summary>
 public static class Motivos
 {
  public const string Host="HOST";
  public const string Intervalo="INTERVALO";
  public const string Estado="ESTADO";
  public const string EstadoGuardian="ESTADO_GUARDIAN";
  public const string TentativaNoFuturo="ULTIMA_TENTATIVA_NO_FUTURO";
  public const string SucessoNoFuturo="ULTIMO_SUCESSO_NO_FUTURO";
  public const string LeituraNoFuturo="LEITURA_DO_REGISTRO_NO_FUTURO";
  public const string VarreduraDistante="PROXIMA_VARREDURA_DISTANTE_DEMAIS";
  public const string CompletoSemSucesso="COMPLETO_SEM_SUCESSO";
  public const string RegistrosSemLeitura="REGISTROS_SEM_LEITURA";
  public const string RegistrosSemCallback="REGISTROS_SEM_CALLBACK";
  public const string CallbackInvalido="CALLBACK_INVALIDO";
  public const string RegistroNulo="REGISTRO_NULO";
  public const string ReservaVazia="RESERVA_VAZIA";
  public const string ReservaRepetida="RESERVA_REPETIDA";
  public const string ChaveRepetida="CHAVE_REPETIDA";
  public const string Pedido="PEDIDO_INVALIDO";
  public const string Item="ITEM_INVALIDO";
  public const string Centro="CENTRO_FORA_DO_ESCOPO";
  public const string Chave="CHAVE_NAO_CASA_COM_PEDIDO_ITEM";
  public const string AtualizacaoNoFuturo="ATUALIZACAO_NO_FUTURO";
  public const string AtualizacaoAposLeitura="ATUALIZACAO_DEPOIS_DA_LEITURA";
  public const string Http="HTTP_FORA_DA_FAIXA";
  public const string Sha="SHA_INVALIDO";
  public const string ShaOrigem="SHA_DE_ORIGEM_INVALIDO";
  public const string JsonAusente="JSON_ENVIADO_AUSENTE";
  public const string JsonGrande="JSON_ENVIADO_GRANDE_DEMAIS";
  public const string MensagemGrande="MENSAGEM_GRANDE_DEMAIS";
  public const string EstadoProtocolo="ESTADO_DE_PROTOCOLO_DESCONHECIDO";
  public const string CriadoIncompleto="CRIADO_SEM_HTTP_2XX_OU_SEM_PROTOCOLO";
  public const string NaoCriadoComProtocolo="NAO_CRIADO_PORTANDO_PROTOCOLO";
  public const string ProtocoloRepetido="PROTOCOLO_REPETIDO";
  public const string ShaNaoConfere="SHA_NAO_CONFERE_COM_O_JSON";
  public const string OrigemForaDaPolitica="ORIGEM_FORA_DA_POLITICA";
  public const string OrigemPedido="ORIGEM_PEDIDO_INVALIDO";
  public const string OrigemItem="ORIGEM_ITEM_INVALIDO";
  public const string OrigemQuantidade="ORIGEM_QUANTIDADE_NEGATIVA";
  public const string OrigemTipoPedido="ORIGEM_TIPO_DE_PEDIDO_INVALIDO";
  public const string OrigemMaterial="ORIGEM_MATERIAL_INVALIDO";
  public const string OrigemGrupoMaterial="ORIGEM_GRUPO_DE_MATERIAL_INVALIDO";
  public const string OrigemFornecedor="ORIGEM_FORNECEDOR_INVALIDO";
  public const string OrigemUnidade="ORIGEM_UNIDADE_INVALIDA";
  public const string OrigemJsonAusente="ORIGEM_JSON_AUSENTE";
  public const string OrigemJsonGrande="ORIGEM_JSON_GRANDE_DEMAIS";
  public const string OrigemJsonDiverge="ORIGEM_JSON_DIVERGE_DOS_CAMPOS";
  public const string DocumentoCallback="DOCUMENTO_CALLBACK_DIVERGE";
  public const string DocumentoDados="DOCUMENTO_SEM_DADOS_DO_PRE_CADASTRO";
  public const string DocumentoId="DOCUMENTO_ID_NAO_E_ZERO";
  public const string DocumentoCodigoItem="DOCUMENTO_CODIGO_DE_ITEM_INVALIDO";
  public const string DocumentoCodigoEmissor="DOCUMENTO_CODIGO_DE_EMISSOR_INVALIDO";
  public const string AmbienteDesconhecido="AMBIENTE_DESCONHECIDO";
  public const string CamposAdicionais="CAMPOS_ADICIONAIS_FORA_DO_FORMATO";
  public const string CampoAdicional="CAMPO_ADICIONAL_DIVERGE";
  public const string JsonDuplicado="CHAVE_JSON_DUPLICADA";
 }

 private static readonly JsonSerializerOptions Strict=new(JsonSerializerDefaults.Web){UnmappedMemberHandling=JsonUnmappedMemberHandling.Disallow};
 private static readonly string[] States=["MM_NOT_STARTED","MM_SAP_COMPLETE","MM_COLLECTING","MM_SAP_AUTHENTICATION_REQUIRED","MM_SAP_AUTHORIZATION_REQUIRED","MM_SAP_QUERY_REJECTED","MM_SAP_TIMEOUT","MM_SAP_UNAVAILABLE","MM_SAP_RESPONSE_INVALID","MM_SAP_PROVIDER_UNAVAILABLE","MM_COLLECTOR_UNAVAILABLE","MM_VM_STOPPED"];
 private static readonly string[] GuardianStates=["MM_GUARDIAN_DESATIVADO","MM_GUARDIAN_PRONTO","MM_GUARDIAN_VERIFICADO","MM_GUARDIAN_COM_BLOQUEIOS","MM_GUARDIAN_BLOQUEADO_DATA","MM_GUARDIAN_BLOQUEADO_LEASE","MM_GUARDIAN_INDISPONIVEL"];

 // AS CONDICOES ESTAO SEPARADAS, uma por "if", e nao mais encadeadas em "||". A separacao preserva
 // o curto-circuito exatamente - Reject nao retorna -, e isso IMPORTA aqui: "ids.Add" e "keys.Add"
 // tem efeito colateral e, encadeados, nao rodavam quando uma condicao anterior ja era verdadeira.
 // A ordem continua a mesma, entao o que era recusado antes e recusado agora, pelo mesmo motivo.
 public static void Validate(MmPurchaseOrderSnapshot value)
 {
  var now=DateTimeOffset.UtcNow;
  // A PERGUNTA FRACA, de proposito: este guarda ve o DOCUMENTO, nao o perfil do processo, e
  // nao tem como saber de que ambiente ele deveria ser - Validate nao confere origem nem client.
  // Quem tem o ambiente em maos faz a pergunta forte: o MmSnapshotReadSource e o
  // PhysicalMonitorClient chamam EhMaquinaDe, e e la que "ambiente de QAS na maquina de producao"
  // e recusado. Ver MaquinasAprovadas.
  if(!MaquinasAprovadas.EhHostAprovado(value.Host))Reject(Motivos.Host);
  if(value.IntervalSeconds!=180)Reject(Motivos.Intervalo);
  if(!States.Contains(value.State))Reject(Motivos.Estado);
  if(!GuardianStates.Contains(value.GuardianState))Reject(Motivos.EstadoGuardian);
  if(value.LastAttemptUtc>now.AddSeconds(5))Reject(Motivos.TentativaNoFuturo);
  if(value.LastSuccessUtc>now.AddSeconds(5))Reject(Motivos.SucessoNoFuturo);
  if(value.RegistryReadUtc>now.AddSeconds(5))Reject(Motivos.LeituraNoFuturo);
  if(value.NextPollUtc>now.AddSeconds(275))Reject(Motivos.VarreduraDistante);
  if(value.State=="MM_SAP_COMPLETE"&&(value.LastSuccessUtc is null||(value.LastAttemptUtc is {} a&&value.LastSuccessUtc<a)))Reject(Motivos.CompletoSemSucesso);
  if(value.GuardianRecords.Count>0&&value.RegistryReadUtc is null)Reject(Motivos.RegistrosSemLeitura);
  if(value.GuardianRecords.Count>0&&value.GuardianCallback is null)Reject(Motivos.RegistrosSemCallback);
  if(value.GuardianCallback is not null)ValidateCallback(value.GuardianCallback);
  foreach(var row in value.Items)ValidateSource(row);
  var keys=new HashSet<string>(StringComparer.Ordinal);var ids=new HashSet<Guid>();var protocols=new HashSet<long>();
  foreach(var row in value.GuardianRecords)
  {
   if(row is null)Reject(Motivos.RegistroNulo);
   if(row.ReservaId==Guid.Empty)Reject(Motivos.ReservaVazia);
   if(!ids.Add(row.ReservaId))Reject(Motivos.ReservaRepetida);
   if(!keys.Add(row.Chave))Reject(Motivos.ChaveRepetida);
   if(!Digits(row.Pedido,10))Reject(Motivos.Pedido);
   if(!Digits(row.Item,5))Reject(Motivos.Item);
   if(row.Centro is not("3011" or "3008"))Reject(Motivos.Centro);
   if(row.Chave!="3000/"+row.Pedido+"/"+row.Item)Reject(Motivos.Chave);
   if(row.AtualizadoUtc>now.AddSeconds(5))Reject(Motivos.AtualizacaoNoFuturo);
   // Com RegistryReadUtc nulo a comparacao levantada e falsa e NAO recusa, como antes.
   if(row.AtualizadoUtc>value.RegistryReadUtc?.AddSeconds(5))Reject(Motivos.AtualizacaoAposLeitura);
   if(row.Http is <100 or >599)Reject(Motivos.Http);
   if(!Hash(row.Sha256))Reject(Motivos.Sha);
   if(!Hash(row.SourceSha256))Reject(Motivos.ShaOrigem);
   if(row.JsonEnviado is null)Reject(Motivos.JsonAusente);
   if(row.JsonEnviado.Length>65536)Reject(Motivos.JsonGrande);
   if(row.Mensagem?.Length>400)Reject(Motivos.MensagemGrande);
   if(row.Estado is not(EstadoProtocoloMm.Criado or EstadoProtocoloMm.Recusado or EstadoProtocoloMm.Indeterminado))Reject(Motivos.EstadoProtocolo);
   if(row.Estado==EstadoProtocoloMm.Criado&&(row.Http is not(>=200 and <300)||row.ProtocoloId is not >0))Reject(Motivos.CriadoIncompleto);
   if(row.Estado!=EstadoProtocoloMm.Criado&&row.ProtocoloId is not null)Reject(Motivos.NaoCriadoComProtocolo);
   if(row.ProtocoloId is {} protocol&&!protocols.Add(protocol))Reject(Motivos.ProtocoloRepetido);
   if(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(row.JsonEnviado)))!=row.Sha256)Reject(Motivos.ShaNaoConfere);
   // O AMBIENTE SAI DO PROPRIO SNAPSHOT (Origin+Client), e nao de quem esta validando: um
   // snapshot do QAS120 lido por um processo do DEV tem de continuar valido, e o que precisa
   // casar e o campo 1006 do payload com o ambiente DAQUELE snapshot.
   ValidateGuardianDocument(row,value.GuardianCallback!,
    FugaTES.Aplicacao.Configuracao.AmbientesSap.Por(value.Origin,value.Client)?.Nome);
  }
 }
 private static void ValidateSource(PedidoCompraMmLeitura row)
 {
  if(!MmCollectionPolicy.Eligible(row))Reject(Motivos.OrigemForaDaPolitica);
  if(!Digits(row.Pedido,10))Reject(Motivos.OrigemPedido);
  if(!Digits(row.Item,5))Reject(Motivos.OrigemItem);
  if(row.Quantidade<0)Reject(Motivos.OrigemQuantidade);
  if(!Code(row.TipoPedido,4))Reject(Motivos.OrigemTipoPedido);
  if(!Code(row.Material,40,true))Reject(Motivos.OrigemMaterial);
  if(!Code(row.GrupoMaterial,9,true))Reject(Motivos.OrigemGrupoMaterial);
  if(!Code(row.Fornecedor,20))Reject(Motivos.OrigemFornecedor);
  if(!Code(row.Unidade,3))Reject(Motivos.OrigemUnidade);
  if(row.Json is null)Reject(Motivos.OrigemJsonAusente);
  if(row.Json.Length>65536)Reject(Motivos.OrigemJsonGrande);
  var expected=JsonSerializer.SerializeToNode(new{CreationDate=row.DataCriacao!.Value.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),PurchaseOrder=row.Pedido,PurchaseOrderType=row.TipoPedido,CompanyCode=row.Empresa,Supplier=row.Fornecedor,PurchasingProcessingStatus=row.EstadoSap,
   _PurchaseOrderItem=new{PurchaseOrder=row.Pedido,PurchaseOrderItem=row.Item,Plant=row.Centro,Material=row.Material,MaterialGroup=row.GrupoMaterial,OrderQuantity=row.Quantidade,PurchaseOrderQuantityUnit=row.Unidade}});
  if(!JsonNode.DeepEquals(expected,JsonNode.Parse(row.Json,new JsonNodeOptions(),new JsonDocumentOptions{MaxDepth=8})))Reject(Motivos.OrigemJsonDiverge);
 }
 private static void ValidateGuardianDocument(RegistroProtocoloMm row,string callback,string? ambiente)
 {
  using var document=JsonDocument.Parse(row.JsonEnviado,new JsonDocumentOptions{MaxDepth=8});NoDuplicates(document.RootElement);
  var dto=JsonSerializer.Deserialize<ProtocoloPreCadastroMmRequest>(row.JsonEnviado,Strict);
  if(dto?.Configuracao?.UrlParaRetorno!=callback)Reject(Motivos.DocumentoCallback);
  // Separado do padrao "is not {} data": o compilador so considera "data" atribuido no ramo que
  // CASA, e nao enxerga que o "if" acima nunca retorna. Na cadeia "||" original o curto-circuito
  // dava essa garantia dentro da propria expressao.
  var data=dto!.DadosProtocoloPreCadastro;
  if(data is null)Reject(Motivos.DocumentoDados);
  if(data.Id!=0)Reject(Motivos.DocumentoId);
  if(!Code(data.CodigoItem,30)||data.CodigoItem=="0")Reject(Motivos.DocumentoCodigoItem);
  if(!Code(data.CodigoEmissor,20)||data.CodigoEmissor=="0")Reject(Motivos.DocumentoCodigoEmissor);
  var fields=dto!.DadosProtocoloPreCadastro.CamposAdicionais;
  // O 1006 (indice 6) era "0" e passou a levar o AMBIENTE em 07/11/2026.
  if(FugaTES.Aplicacao.Configuracao.AmbientesBanco.PorNome(ambiente) is null)Reject(Motivos.AmbienteDesconhecido);
  string[] expected=["E",row.Centro,"0","0","0",row.Pedido,ambiente!,"0","0",row.Item];
  if(fields is null||fields.Count!=10||fields.Any(x=>x is null)||fields.Select(x=>x.Numero).Distinct().Count()!=10)Reject(Motivos.CamposAdicionais);
  foreach(var field in fields)if(field.Numero is <1000 or >1009||field.Valor!=expected[field.Numero-1000])Reject(Motivos.CampoAdicional);
 }
 private static void NoDuplicates(JsonElement value)
 {
  if(value.ValueKind==JsonValueKind.Object){var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);foreach(var p in value.EnumerateObject()){if(!names.Add(p.Name))Reject(Motivos.JsonDuplicado);NoDuplicates(p.Value);}}
  else if(value.ValueKind==JsonValueKind.Array)foreach(var x in value.EnumerateArray())NoDuplicates(x);
 }
 private static bool Hash(string? value)=>value is not null&&Regex.IsMatch(value,"^[0-9A-F]{64}$",RegexOptions.CultureInvariant);
 private static bool Digits(string? value,int max)=>value is not null&&value.Length>0&&value.Length<=max&&value.All(char.IsAsciiDigit)&&value.Any(x=>x!='0');
 private static bool Code(string? value,int max,bool allowEmpty=false)=>value is not null&&value.Length<=max&&(allowEmpty&&value.Length==0||value.Length>0&&Regex.IsMatch(value,"^[A-Za-z0-9._-]+$",RegexOptions.CultureInvariant));
 private static void ValidateCallback(string value)
 {if(!Uri.TryCreate(value,UriKind.Absolute,out var uri)||uri.Scheme!="https"||uri.UserInfo.Length!=0||uri.Query.Length!=0||uri.Fragment.Length!=0)Reject(Motivos.CallbackInvalido);}

 /// <summary>A mensagem da excecao: o codigo do protocolo e o motivo, separados por "_".</summary>
 /// <remarks>
 /// O SEPARADOR E "_" E NAO ":" porque o filtro do worker so deixa passar letras, digitos e
 /// sublinhado. Com dois-pontos a mensagem seria descartada como "pode conter dado sensivel" e a
 /// recusa voltaria a nao dizer nada - o defeito que isto existe para corrigir.
 /// </remarks>
 public static string Mensagem(string motivo)=>Codigo+"_"+motivo;

 [System.Diagnostics.CodeAnalysis.DoesNotReturn] private static void Reject(string motivo)=>throw new InvalidOperationException(Mensagem(motivo));
 private static string RejectionSummary(RegistroProtocoloMm row)
 {
  var safe=$"Guardian recusou a requisição (HTTP {row.Http}); conferir dados/permissão.";
  var match=Regex.Match(row.Mensagem??"",@"^Guardian recusou a requisição \(HTTP ([0-9]{3})\)\. Código: (-?[0-9]{1,9}|(?:E_|GUARDIAN_)[A-Z0-9_]{1,40})\.",RegexOptions.CultureInvariant);
  if(match.Success&&int.TryParse(match.Groups[1].Value,out var status)&&status==row.Http)return $"Guardian recusou a requisição (HTTP {row.Http}). Código: {match.Groups[2].Value}.";
  return safe;
 }
 public static MmPurchaseOrderSnapshot ForRead(MmPurchaseOrderSnapshot value)
 {
  Validate(value);
  return value with{GuardianRecords=value.GuardianRecords.Select(row=>row with{Mensagem=row.Estado switch
   {EstadoProtocoloMm.Criado=>"Protocolo Guardian confirmado.",EstadoProtocoloMm.Recusado when FugaTES.Aplicacao.Servicos.Mm.MmRetryPolicy.IsPrecheck(row.Mensagem)=>row.Mensagem,
    EstadoProtocoloMm.Recusado=>RejectionSummary(row),_=>"Registro sem resultado externo comprovado; não reenviar automaticamente."}}).ToArray()};
 }
}
