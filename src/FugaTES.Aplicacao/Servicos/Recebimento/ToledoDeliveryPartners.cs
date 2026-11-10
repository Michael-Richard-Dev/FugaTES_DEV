using System.Text.Json;
using System.Text.Json.Nodes;
using FugaTES.Aplicacao.CasosDeUso.Recebimento;
using FugaTES.Aplicacao.Modelos.Recebimento;
namespace FugaTES.Aplicacao.Servicos.Recebimento;

public enum ToledoSupplierStatus { Found, NotFound, NotSupplier, Blocked, Unavailable, InvalidResponse }
public sealed record ToledoSupplierResult(ToledoSupplierStatus Status,string? BusinessPartner=null,string? Supplier=null,
 string? SupplierName=null,string? AccountGroup=null,int? HttpStatus=null,string? ResponseSha256=null,
 // A CATEGORIA DO PARCEIRO NO SAP: "1" pessoa fisica, "2" pessoa juridica.
 //
 // A consulta JA lia e JA exigia este campo ("1" ou "2") antes de 10/11/2026 - ela so nao o
 // devolvia. Expor o que ja era validado foi o que permitiu atender "o PF/PJ tem de ser buscado no
 // SAP" sem acrescentar nenhuma ida a rede no caminho da pesagem.
 //
 // Os dois numeros nao sao palpite sobre o padrao do SAP: estao declarados neste repositorio em
 // EnviarClienteSapParaEmissorToledoCasoDeUso (CategoriaPessoaFisica=1, CategoriaPessoaJuridica=2).
 string? Category=null);
public interface IToledoSupplierLookup
{ Task<ToledoSupplierResult> FindAsync(string code,CancellationToken ct); }
public sealed class ToledoDeliveryPartnerException(string code,int status,int? index=null,string? bp=null):Exception(code)
{ public string Code{get;}=code;public int HttpStatus{get;}=status;public int? Index{get;}=index;public string? BusinessPartner{get;}=bp; }
public sealed record ToledoDeliveryPartnerItem(int Indice,string OriginalCode,string Code,string Name,string Source,
 string? SapBusinessPartner=null,string? SapSupplier=null,string? AccountGroup=null,int? HttpStatus=null,string? ResponseSha256=null,
 // O DONO ORIGINAL E A CATEGORIA, dentro da prova.
 //
 // Os dois existem para a regra do PJ de 10/11/2026 - quando o parceiro de ENTREGA, validado no
 // SAP, difere do dono, os DOIS campos passam a ser o de entrega. Guardar o dono original aqui e o
 // que torna a decisao RECALCULAVEL: o Apply reescreve o IdParceiro, entao quem olhar o documento
 // depois nao teria mais como saber se houve troca. Sem isso eu precisaria de um booleano "o
 // parceiro de entrega venceu", e booleano em prova e afirmacao sem lastro.
 string? OriginalOwner=null,string? Category=null)
{
 /// <summary>Pessoa juridica, segundo o SAP: a categoria "2".</summary>
 public bool EhPessoaJuridica=>Category=="2";

 /// <summary>
 /// O PARCEIRO DE ENTREGA VENCEU NESTE ITEM? Verdadeiro so quando as quatro coisas valem juntas:
 /// o codigo veio do SAP (nao e o padrao do Guardian), a categoria e PJ, o dono original esta
 /// registrado e o codigo de entrega DIFERE dele.
 ///
 /// PF nao entra: o operador foi explicito de que o PF tem regra propria, e ela vive em outra
 /// camada (o BusinessPartnerPropriedade da evidencia do ticket).
 /// </summary>
 /// <remarks>
 /// O DONO TEM DE TER IDENTIDADE para a regra valer. Documento com IdParceiro zerado existe no
 /// historico, e ali nao ha com o que comparar: a regra nao se aplica, o documento segue valido.
 /// </remarks>
 public bool EntregaVence=>Source=="SAP_SUPPLIER_GET"&&EhPessoaJuridica&&OriginalOwner is not null&&
  ToledoBusinessPartnerCode.Key(OriginalOwner) is{Length:>0}dono&&ToledoBusinessPartnerCode.Key(Code)!=dono;
}
public sealed record ToledoDeliveryPartnerProof(string Version,string OriginalSha256,DateTimeOffset CheckedAt,
 IReadOnlyList<ToledoDeliveryPartnerItem> Items);

// Frozen admission evidence. Never substitutes the original Guardian document/fingerprint.
public static class ToledoDeliveryPartners
{
 /// <summary>
 /// A VERSAO QUE ESTA PECA PASSA A GRAVAR. A V2 acrescentou dois campos a cada item -
 /// OriginalOwner e Category -, que a regra do PJ de 10/11/2026 exige.
 /// </summary>
 public const string Version="TOLEDO_DELIVERY_BP_V2";

 /// <summary>
 /// A VERSAO ANTERIOR CONTINUA SENDO ACEITA NO Apply, e isso nao e indulgencia.
 ///
 /// A prova e PERSISTIDA: ela vai para um evento de auditoria e e lida de volta quando o documento
 /// e enviado ao SAP. No DEV110 e no QAS120 existem provas gravadas ANTES de 10/11/2026, sem os
 /// dois campos novos. Recusa-las faria toda pesagem com prova capturada e ainda nao enviada parar
 /// com 422 - um estrago que a mudanca nao precisa causar.
 ///
 /// O QUE A V1 **NAO** PODE FAZER E A REGRA NOVA. Ela nao carrega a categoria do SAP, logo nao
 /// prova que o parceiro e pessoa juridica; aplicar a regra sobre ela seria decidir sentido de
 /// lancamento por omissao. Prova V1 recebe exatamente a semantica de antes - o dono do contrato
 /// vence -, que era a correta enquanto a regra nao existia.
 /// </summary>
 public const string VersaoAnterior="TOLEDO_DELIVERY_BP_V1";

 static bool Aceita(string? versao)=>versao==Version||versao==VersaoAnterior;
 public const string Event="toledo_bp_entrega_validado";
 public static string Scalar(JsonNode? node)=>node is null?"":node.GetValueKind()==JsonValueKind.String?node.GetValue<string>():
  node.GetValueKind()==JsonValueKind.Number?node.ToJsonString():throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID",400);
 static JsonNode? Field(JsonObject node,string name)=>node.FirstOrDefault(p=>p.Key.Equals(name,StringComparison.OrdinalIgnoreCase)).Value;
 static void Set(JsonObject node,string name,string value)
 {var key=node.Select(p=>p.Key).SingleOrDefault(k=>k.Equals(name,StringComparison.OrdinalIgnoreCase));if(key is not null)node.Remove(key);node[name]=value;}
 public static string Numeric(string value)
 {if(value.Length is <1 or >10||!value.All(char.IsAsciiDigit))throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID",400);return value.TrimStart('0');}
 static string PartnerKey(string value)=>ToledoBusinessPartnerCode.Key(value)??throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID",400);
 static bool Default(string value)=>string.IsNullOrWhiteSpace(value)||PartnerKey(value).Length==0;
 static IReadOnlyList<JsonObject> Weights(string original)
 {var root=JsonNode.Parse(original,new(),new(){MaxDepth=32}) as JsonObject??throw new JsonException();
  var items=Field(root,"to_Pesagem") as JsonArray??throw new JsonException();if(items.Count is <1 or >1000)throw new JsonException();
  return items.Select(x=>x as JsonObject??throw new JsonException()).ToArray();}
 public static bool RequiresLookup(string original)=>Weights(original).Any(w=>!Default(Scalar(Field(w,"IdParceiroEntrega"))));

 /// <summary>
 /// O PARCEIRO DE ENTREGA VENCEU A PROJECAO DO DONO neste item do documento?
 ///
 /// Existe para o montador do payload do SAP. Ate 10/11/2026 ele sobrescrevia o IdParceiro com o
 /// parceiro DO CONTRATO em todo item ("Only the owner is projected"), o que desfaria a regra do
 /// PJ no caminho - o Apply reescreve o campo e a projecao reescrevia de volta.
 ///
 /// A resposta sai da PROVA, nao do documento ja alterado: depois do Apply o IdParceiro e o de
 /// entrega, e olhar o documento nao diria mais se houve troca.
 /// </summary>
 public static bool EntregaVenceuNoIndice(ToledoDeliveryPartnerProof? proof,int indice)
  // Version==Version e proposital: prova da VERSAO ANTERIOR nunca faz o parceiro de entrega
  // vencer, porque ela nao carrega a categoria do SAP que prova o PJ.
  =>proof is not null&&proof.Version==Version&&proof.Items is not null&&
    proof.Items.SingleOrDefault(p=>p is not null&&p.Indice==indice) is{}p&&p.EntregaVence&&SupplierValid(p);
 public static async Task<ToledoDeliveryPartnerProof> ValidateAsync(string original,IToledoSupplierLookup? lookup,CancellationToken ct)
 {
  var items=new List<ToledoDeliveryPartnerItem>();var cache=new Dictionary<string,ToledoSupplierResult>();
  using var deadline=CancellationTokenSource.CreateLinkedTokenSource(ct);deadline.CancelAfter(TimeSpan.FromSeconds(25));
  foreach(var w in Weights(original))
  {
   if(!int.TryParse(Scalar(Field(w,"Indice")),out var index)||index<0)throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID",400);
   var code=Scalar(Field(w,"IdParceiroEntrega"));
   var dono=Scalar(Field(w,"IdParceiro"));
   if(Default(code))
   {
    if(PartnerKey(dono).Length==0)throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID",400,index);
    items.Add(new(index,code,dono,Scalar(Field(w,"ParceiroNome")),"GUARDIAN_DEFAULT",OriginalOwner:dono));continue;
   }
   var key=PartnerKey(code);
   if(lookup is null)throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_VALIDATION_UNAVAILABLE",503,index,code);
   if(!cache.TryGetValue(key,out var result))
   {
    try{result=await lookup.FindAsync(code,deadline.Token);}
    catch(OperationCanceledException)when(ct.IsCancellationRequested){throw;}
    catch{result=new(ToledoSupplierStatus.Unavailable);}
    cache.Add(key,result);
   }
   if(result.Status!=ToledoSupplierStatus.Found)throw new ToledoDeliveryPartnerException(result.Status switch{
    ToledoSupplierStatus.NotFound=>"TOLEDO_DELIVERY_BP_NOT_FOUND",ToledoSupplierStatus.NotSupplier=>"TOLEDO_DELIVERY_BP_NOT_SUPPLIER",
    ToledoSupplierStatus.Blocked=>"TOLEDO_DELIVERY_BP_BLOCKED",ToledoSupplierStatus.InvalidResponse=>"TOLEDO_DELIVERY_BP_INVALID_SAP_RESPONSE",
    _=>"TOLEDO_DELIVERY_BP_VALIDATION_UNAVAILABLE"},result.Status is ToledoSupplierStatus.NotFound or ToledoSupplierStatus.NotSupplier or ToledoSupplierStatus.Blocked?422:result.Status==ToledoSupplierStatus.InvalidResponse?502:503,index,code);
   // O DONO ZERADO NAO E MOTIVO DE RECUSA, e eu quase introduzi isso: existem documentos
   // historicos com IdParceiro "0" e parceiro de entrega valido, e ha teste nomeando esse
   // historico. Sem dono com identidade a regra do PJ nao tem com o que comparar - entao ela nao
   // se aplica -, mas o documento continua valido como era antes.
   var item=new ToledoDeliveryPartnerItem(index,code,code,result.SupplierName??"","SAP_SUPPLIER_GET",result.BusinessPartner,result.Supplier,result.AccountGroup,result.HttpStatus,result.ResponseSha256,dono,result.Category);
   if(!SupplierValid(item))throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_INVALID_SAP_RESPONSE",502,index,code);
   items.Add(item);
  }
  return new(Version,RegistrarPesagemToledoCasoDeUso.Fingerprint(original),DateTimeOffset.UtcNow,items);
 }
 static bool SupplierValid(ToledoDeliveryPartnerItem item)
 {
  // A CATEGORIA E O DONO ORIGINAL ENTRAM NA VALIDACAO DA V2: sem eles a regra do PJ nao tem
  // lastro, e a consulta ao SAP ja exige a categoria ("1" ou "2") antes de devolver Found.
  // OriginalOwner PRESENTE (nao nulo) e o que prova que a prova e da V2; ele NAO precisa ter
  // identidade, porque documento com dono zerado existe e continua valido - ver o comentario do
  // ValidateAsync. Quem exige identidade e a regra do PJ, em EntregaVence.
  try{return item.Category is "1" or "2"&&item.OriginalOwner is not null&&SupplierValidAnterior(item);}catch{return false;}
 }

 /// <summary>
 /// A VALIDACAO DA PROVA ANTERIOR, exatamente como era antes de 10/11/2026 - nem mais frouxa nem
 /// mais severa. Ela existe separada para que a compatibilidade com a V1 seja uma regra DITA, e
 /// nao um "if" solto dentro da validacao nova.
 /// </summary>
 static bool SupplierValidAnterior(ToledoDeliveryPartnerItem item)
 {
  try{return item.HttpStatus==200&&PartnerKey(item.Code).Length>0&&PartnerKey(item.SapBusinessPartner??"")==PartnerKey(item.Code)&&PartnerKey(item.SapSupplier??"")==PartnerKey(item.Code)&&
   !string.IsNullOrWhiteSpace(item.Name)&&item.Name.Length<=80&&!item.Name.Any(char.IsControl)&&
   !string.IsNullOrWhiteSpace(item.AccountGroup)&&item.AccountGroup.Length<=4&&item.ResponseSha256 is{Length:64}&&item.ResponseSha256.All(char.IsAsciiHexDigit);}catch{return false;}
 }
 public static string Apply(string original,ToledoDeliveryPartnerProof? proof)
 {
  if(proof is null||!Aceita(proof.Version)||proof.CheckedAt==default||proof.OriginalSha256!=RegistrarPesagemToledoCasoDeUso.Fingerprint(original)||proof.Items is null)
   throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_PROOF_REQUIRED",422);
  // A prova anterior nao tem os dois campos novos, entao ela so pode produzir a semantica antiga.
  var regraDoPj=proof.Version==Version;
  var root=JsonNode.Parse(original) as JsonObject??throw new JsonException();var weights=Field(root,"to_Pesagem") as JsonArray??throw new JsonException();
  if(proof.Items.Count!=weights.Count||proof.Items.Any(p=>p is null)||proof.Items.Select(p=>p.Indice).Distinct().Count()!=weights.Count)throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_PROOF_INVALID",422);
  foreach(var node in weights)
  {
   var w=(JsonObject)node!;var index=int.Parse(Scalar(Field(w,"Indice")),System.Globalization.CultureInfo.InvariantCulture);
   var p=proof.Items.SingleOrDefault(p=>p.Indice==index);var originalCode=Scalar(Field(w,"IdParceiroEntrega"));
   var originalOwner=Scalar(Field(w,"IdParceiro"));
   // A PROVA TEM DE ESTAR AMARRADA AO DOCUMENTO NOS DOIS CAMPOS. O dono original entrou na prova
   // para a regra do PJ ser recalculavel aqui; se ele nao corresponder ao documento, a prova e de
   // outro documento e nada e aplicado.
   if(p is null||p.OriginalCode!=originalCode||(regraDoPj&&p.OriginalOwner!=originalOwner))throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_PROOF_INVALID",422);
   var valid=Default(originalCode)?p.Source=="GUARDIAN_DEFAULT"&&p.Code==originalOwner&&p.Name==Scalar(Field(w,"ParceiroNome"))&&PartnerKey(p.Code).Length>0:
    p.Source=="SAP_SUPPLIER_GET"&&p.Code==originalCode&&(regraDoPj?SupplierValid(p):SupplierValidAnterior(p));
   if(!valid)throw new ToledoDeliveryPartnerException("TOLEDO_DELIVERY_BP_PROOF_INVALID",422);
   Set(w,"IdParceiroEntrega",p.Code);Set(w,"ParceiroEntregaNome",p.Name);
   // A REGRA DO PJ, pedida pelo operador em 10/11/2026.
   //
   // Quando o parceiro de ENTREGA vem preenchido, e validado no SAP, a categoria do SAP diz PESSOA
   // JURIDICA e o codigo DIFERE do dono, os dois campos passam a ser o de entrega. O caso do
   // parceiro de entrega em branco ja fazia o inverso desde antes - o dono preenchia os dois - e
   // continua igual.
   //
   // O NOME ACOMPANHA O CODIGO, e isso e decisao de engenharia: deixar o nome do dono anterior ao
   // lado de um codigo novo seria gravar no documento do SAP uma inconsistencia que ninguem pediu.
   //
   // PF nao entra aqui. O operador foi explicito de que o PF tem regra propria, e ela vive na
   // evidencia do ticket (BusinessPartnerPropriedade), nao nesta peca.
   if(regraDoPj&&p.EntregaVence){Set(w,"IdParceiro",p.Code);Set(w,"ParceiroNome",p.Name);}
  }
  return root.ToJsonString();
 }
}
