using FugaTES.Aplicacao.Servicos.Recebimento;
using System.Globalization;
using System.Numerics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Modelos.Recebimento;
namespace FugaTES.Integracao.SAP.Http;

public sealed class ToledoSapPayloadException(string code):Exception(code)
{ public string Code {get;}=code; }
public sealed record ToledoSapPayloadOptions(string? LocalTimeZoneId=null,bool RequireMeasuredQuality=true);
public sealed record ToledoSapPreparedPayload(string Json,string Sha256,string IdPesagem,string SistemaBalanca,string Centro,long EpochMilliseconds)
{ public const string Version="TOLEDO_SAP_ODATA_V1"; public ToledoDeliveryPartnerProof? DeliveryPartners {get;init;} public IReadOnlyList<FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapParceiroAuditado> ParceirosContrato {get;init;}=[]; }

// Outbound projection: the stored Guardian document is never overwritten.
public static partial class ToledoSapODataPayload
{
 public static ToledoSapPreparedPayload Prepare( FugaTES.Aplicacao.Servicos.Recebimento.DocumentoToledoSap document,ToledoSapPayloadOptions options)
 {
  var projected=ToledoDeliveryPartners.Apply(document.DocumentoJson,document.DeliveryPartners);
  return PrepareWithContractPartners(projected,options,document.RecebidoEm,document.ContratosSap,document.DeliveryPartners) with{DeliveryPartners=document.DeliveryPartners};
 }
 /// <param name="delivery">
 /// A PROVA DO PARCEIRO DE ENTREGA, para a projecao do dono respeitar a regra do PJ. Nula preserva
 /// o comportamento de antes de 10/11/2026 - o dono do contrato vence sempre -, que e o que vale
 /// para quem chama sem prova.
 /// </param>
 public static ToledoSapPreparedPayload PrepareWithContractPartners(string original,ToledoSapPayloadOptions options,DateTimeOffset received,IReadOnlyList<FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapContratoFonte> sources,FugaTES.Aplicacao.Servicos.Recebimento.ToledoDeliveryPartnerProof? delivery=null)
 {
  var partners=FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapContractPartners.Resolve(original,received,sources);
  return PrepareCore(original,options,Projection.Current,true,partners,delivery) with{ParceirosContrato=partners};
 }
 public static ToledoSapPreparedPayload Prepare(string original,ToledoSapPayloadOptions options)
  =>PrepareCore(original,options,Projection.Current,true);
 private enum Projection {Current,BeforeNameTruncation,BeforeDecimalAndUserNormalization,DirectionOnly,LegacyNumeric}
 private static ToledoSapPreparedPayload PrepareCore(string original,ToledoSapPayloadOptions options,Projection projection,bool validateEntry,IReadOnlyList<FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapParceiroAuditado>? partners=null,FugaTES.Aplicacao.Servicos.Recebimento.ToledoDeliveryPartnerProof? delivery=null)
 {
  if(Encoding.UTF8.GetByteCount(original)>1048576)throw Bad("SAP_PAYLOAD_TOO_LARGE");
  var root=JsonNode.Parse(original,new(){PropertyNameCaseInsensitive=false},new(){MaxDepth=32}) as JsonObject??throw Bad("SAP_PAYLOAD_OBJECT_REQUIRED");
  Names(root,["SistemaBalanca","DataPesagem","TipoPesagem","IdPesagem","UsuarioPesagem","UsuarioClassificacao","IdPlanejamento","Centro","IdAgendamento","IdTransportadora","PesoBruto","PesoTara","Material","PesoAntesDesconto","PesoAposDesconto","NomeMotorista","CpfMotorista","Placa","Observacao","to_QualidPes","to_Pesagem"]);
  // O IdTransportadora VAI AO SAP COMO VEIO DO GUARDIAN, inclusive alfanumerico - decisao do
  // operador em 09/11/2026: "tem que ir o IdTransportadora que esta vindo do Guardian, normal".
  //
  // A pesagem 0030426 parou aqui com SAP_IDENTIFIER_INVALID_IDTRANSPORTADORA e postIniciado=false:
  // o campo chegava "FU000002" e esta linha exigia digitos. E A SEGUNDA COPIA DA MESMA REGRA - o
  // receptor ja fora corrigido horas antes, e eu afirmei, errado, que o campo nao chegava ao SAP.
  // Ele chega: esta na lista de campos projetados logo acima.
  //
  // So na projecao ATUAL. As historicas reproduzem bytes ja auditados e continuam exigindo
  // digitos - corrigi-las seria reescrever o que foi enviado, nao corrigir o que vai sair.
  // A varredura de 09/11/2026: os campos que carregam CODIGO DE CADASTRO DO GUARDIAN aceitam
  // forma de codigo; Centro e IdPesagem continuam numeros, porque sao numero por natureza - o
  // Centro e lista fechada e o IdPesagem vai ao SAP com PadLeft(10,'0'). O inventario completo,
  // com o motivo de cada um, esta no receptor (ToledoPesagemCallbackDto).
  foreach(var name in new[]{"IdPesagem","Centro","IdPlanejamento","IdTransportadora","Material"})
   if(root.ContainsKey(name))root[name]=(name is "IdTransportadora" or "Material" or "IdPlanejamento")&&projection==Projection.Current
    ? GuardianIdentifier(root[name],name,false)
    : Identifier(root[name],name,name is "IdPesagem" or "Centro");
  // IdAgendamento VAI SEMPRE EM BRANCO ao SAP - decisao do operador em 08/11/2026.
  //
  // No Guardian ele e rotulo, "uma forma de o pessoal se localizar": vem "Contrato 5", "ACM-6-D".
  // No SAP o campo e identificador. Mandar o rotulo e recusa certa; e inventar um numero no lugar
  // seria pior - um identificador que nos criamos nao corresponde a agendamento nenhum.
  //
  // O campo CONTINUA sendo enviado, vazio, porque a entidade do SAP o espera. O valor original
  // nao se perde: o documento recebido e gravado inteiro, como veio do Guardian.
  //
  // SO NA PROJECAO ATUAL. As demais reproduzem payloads HISTORICOS auditados, byte a byte, e
  // apagar o campo nelas reescreveria o que ja foi enviado um dia - os testes de reproducao
  // pegaram isso na primeira rodada. Historico se reproduz, nao se corrige.
  //
  // E so QUANDO O CAMPO VEM. A primeira versao escrevia root["IdAgendamento"]="" sempre, e isso
  // ACRESCENTAVA a propriedade em payload que nunca a trouxe - mudanca de forma para quem nao
  // pediu nada. O Guardian manda o campo em toda pesagem, entao esvaziar o que vem produz o
  // mesmo efeito pratico com menos mudanca.
  if(projection==Projection.Current){if(root.ContainsKey("IdAgendamento"))root["IdAgendamento"]="";}
  else if(root.ContainsKey("IdAgendamento"))root["IdAgendamento"]=Identifier(root["IdAgendamento"],"IdAgendamento",false);
  if(projection is Projection.Current or Projection.BeforeNameTruncation or Projection.BeforeDecimalAndUserNormalization)root["IdPesagem"]=SapWeighingId(root["IdPesagem"]);
  if(projection is Projection.Current or Projection.BeforeNameTruncation)
  {
   if(root.ContainsKey("UsuarioPesagem"))root["UsuarioPesagem"]=SapWeighingUser(Text(root["UsuarioPesagem"]));
   foreach(var name in new[]{"PesoBruto","PesoTara","PesoAntesDesconto","PesoAposDesconto"})NormalizeDecimalField(root,name);
  }
  if(projection==Projection.Current)LimitSapName(root,"NomeMotorista",20);
  var direction=SapWeighingType(root["TipoPesagem"]);
  root["TipoPesagem"]=projection==Projection.LegacyNumeric?(direction=="E"?"1":"2"):direction;
  var id=Identifier(root["IdPesagem"],"IdPesagem",true);var center=Identifier(root["Centro"],"Centro",true);
  if(!string.Equals(Text(root["SistemaBalanca"]),"Toledo",StringComparison.OrdinalIgnoreCase))throw Bad("SAP_SYSTEM_INVALID");
  root["SistemaBalanca"]="Toledo";
  var ms=Date(Text(root["DataPesagem"]),options.LocalTimeZoneId);root["DataPesagem"]=$"/Date({ms.ToString(CultureInfo.InvariantCulture)})/";
  if(root["to_QualidPes"] is not JsonArray input||input.Count>1000)throw Bad("SAP_QUALITY_ARRAY_REQUIRED");
  var qualities=new JsonArray();var keys=new HashSet<string>(StringComparer.Ordinal);
  foreach(var item in input)
  {
   if(item is not JsonObject q)throw Bad("SAP_QUALITY_OBJECT_REQUIRED");
   Names(q,["Tipo","Grupo","ValorAferido"]);var type=Text(q["Tipo"]);var value=Scalar(q["ValorAferido"]);
   if(projection is Projection.Current or Projection.BeforeNameTruncation&&!string.IsNullOrWhiteSpace(value))value=NormalizeDecimalText(value);
   if(string.IsNullOrWhiteSpace(type)&&(string.IsNullOrWhiteSpace(value)||Decimal(value)==0m))continue;
   if(string.IsNullOrWhiteSpace(type)||string.IsNullOrWhiteSpace(value)||Decimal(value)<0)throw Bad("SAP_MEASURED_QUALITY_REQUIRED");
   // Proven Guardian aliases from the operator's working SAP contract; never invent a measurement.
   type=type switch {"1"=>"IMPUREZA","2"=>"UMIDADE",_=>type};
   if(!keys.Add(type))throw Bad("SAP_QUALITY_DUPLICATE");
   q["Tipo"]=type;
   q["ValorAferido"]=value;qualities.Add(q.DeepClone());
  }
  if(options.RequireMeasuredQuality&&qualities.Count==0)throw Bad("SAP_MEASURED_QUALITY_REQUIRED");
  root["to_QualidPes"]=qualities;
  if(root["to_Pesagem"] is not JsonArray weights||weights.Count is <1 or >1000)throw Bad("SAP_WEIGHING_ITEMS_REQUIRED");
  if(partners is not null&&(partners.Count!=weights.Count||partners.Any(x=>x is null||!x.Valido)||partners.Select(x=>x.Indice).Distinct().Count()!=partners.Count))throw Bad("SAP_CONTRACT_BINDING_INVALID");
  var indexes=new HashSet<int>();
  foreach(var item in weights)
  {
   if(item is not JsonObject w)throw Bad("SAP_WEIGHING_ITEM_REQUIRED");
   Names(w,["Indice","NrIndiceTotal","ContratoACM","IdParceiro","ParceiroNome","ParceiroCpfCnpj","IdParceiroEntrega","ParceiroEntregaNome","ObservacaoPesagem","PercentualDesdobro","PesoAntesDesconto","PesoAposDesconto","ChaveAcessoNFe"]);
   if(partners is not null)
   {
    if(!int.TryParse(Scalar(w["Indice"]),NumberStyles.None,CultureInfo.InvariantCulture,out var index))throw Bad("SAP_CONTRACT_BINDING_INVALID");
    var partner=partners.SingleOrDefault(x=>x.Indice==index);
    if(partner is null||partner.ContratoACM!=Scalar(w["ContratoACM"])||partner.Centro!=center||
     FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapContractPartners.NumericKey(partner.Material)!=FugaTES.Aplicacao.Servicos.Recebimento.ToledoSapContractPartners.NumericKey(Scalar(root["Material"])))throw Bad("SAP_CONTRACT_BINDING_INVALID");
    var entrega=Scalar(w["IdParceiroEntrega"]);if(!ToledoBusinessPartnerCode.HasIdentity(entrega))throw Bad("SAP_DELIVERY_PARTNER_REQUIRED");
    // O DONO DO CONTRATO E PROJETADO, SALVO QUANDO O PARCEIRO DE ENTREGA VENCEU.
    //
    // Esta linha sobrescrevia o IdParceiro em TODO item, com o parceiro do contrato - e era
    // deliberada ("Only the owner is projected"). Em 10/11/2026 o operador pediu o contrario para
    // PJ: quando o IdParceiroEntrega vem preenchido, validado no SAP, categoria pessoa juridica e
    // DIFERENTE do dono, ele vence e os dois campos ficam com ele.
    //
    // Sem esta condicao a regra morreria no caminho: o Apply reescreve o IdParceiro e esta linha
    // reescrevia de volta, em silencio, com o documento ja no formato final.
    //
    // A resposta vem da PROVA do parceiro de entrega, nao do documento ja alterado - depois do
    // Apply o campo e o de entrega e olhar o documento nao diria mais se houve troca.
    if(!FugaTES.Aplicacao.Servicos.Recebimento.ToledoDeliveryPartners.EntregaVenceuNoIndice(delivery,index))
     w["IdParceiro"]=partner.IdParceiroSap;
   }
   // A CHAVE DA NF-e SO EXISTE NA ENTRADA, e em saida ela e LIMPA - nao apenas ignorada.
   //
   // O ValidateEntryNfe abaixo RETORNA sem olhar quando a direcao nao e "E": ele valida a entrada
   // e nunca tocou na saida. Entao tudo o que o Guardian pusesse em ChaveAcessoNFe viajava para o
   // SAP numa pesagem "S". Em 30/11/2026, no QAS110, foi uma chave de 30 digitos - que na entrada
   // teria sido recusada por SAP_NFE_ACCESS_KEY_INVALID, porque la sao exigidos 44. Ela so passou
   // porque ninguem olhou.
   //
   // O caminho irmao ja fazia certo, e e dele que sai a regra:
   //   PesagemSapHttpGateway: ChaveAcessoNFe: acm && direction=="E" ? ticket!.ChaveAcessoNFe : null
   //
   // LIMPA PARA "", E NAO REMOVE A PROPRIEDADE. A entidade OData do SAP tem forma fixa, e "" e a
   // forma que os outros campos opcionais ja usam neste mesmo payload (ParceiroCpfCnpj,
   // ObservacaoPesagem). Remover mudaria a forma do que esta comprovado em producao para resolver
   // um problema de conteudo.
   //
   // Fica FORA do "if(validateEntry)" de proposito: limpar nao e validar, e nao pode depender de
   // uma bandeira que existe para outro fim.
   if(direction!="E"&&w.ContainsKey("ChaveAcessoNFe"))w["ChaveAcessoNFe"]="";
   if(validateEntry)ValidateEntryNfe(w,direction);
   if(projection is Projection.Current or Projection.BeforeNameTruncation)foreach(var name in new[]{"PercentualDesdobro","PesoAntesDesconto","PesoAposDesconto"})NormalizeDecimalField(w,name);
   if(projection==Projection.Current){LimitSapName(w,"ParceiroNome",35);LimitSapName(w,"ParceiroEntregaNome",50);}
   foreach(var name in new[]{"ContratoACM","IdParceiro","IdParceiroEntrega"})if(w.ContainsKey(name))w[name]=projection==Projection.Current&&name!="ContratoACM"
    ? GuardianIdentifier(w[name],name,name=="IdParceiro")
    : Identifier(w[name],name,name is "ContratoACM" or "IdParceiro");
   foreach(var name in new[]{"Indice","NrIndiceTotal"}){if(!int.TryParse(Scalar(w[name]),NumberStyles.None,CultureInfo.InvariantCulture,out var n)||n<0)throw Bad("SAP_WEIGHING_INDEX_INVALID");w[name]=n;}
   if(!indexes.Add(w["Indice"]!.GetValue<int>())||w["NrIndiceTotal"]!.GetValue<int>()!=weights.Count)throw Bad("SAP_WEIGHING_INDEX_INVALID");
  }
  var json=root.ToJsonString();return new(json,Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(json))),id,"Toledo",center,ms);
 }
 // Entry requires the real Guardian NF-e key for every item, independently of PF/PJ.
 // Keep the supplied value exact; never generate a default, pad it, or reuse another item's key.
 static void ValidateEntryNfe(JsonObject item,string direction)
 {
  if(direction!="E")return;
  var key=Text(item["ChaveAcessoNFe"]);
  if(string.IsNullOrWhiteSpace(key))throw Bad("SAP_ENTRY_NFE_ACCESS_KEY_REQUIRED");
  if(key.Length!=44||!key.All(char.IsAsciiDigit))throw Bad("SAP_NFE_ACCESS_KEY_INVALID");
 }
 static void Names(JsonObject value,string[] names)
 {
  var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);foreach(var p in value)if(!seen.Add(p.Key))throw Bad("SAP_DUPLICATE_PROPERTY");
  foreach(var expected in names){var actual=value.Select(p=>p.Key).SingleOrDefault(k=>string.Equals(k,expected,StringComparison.OrdinalIgnoreCase));if(actual is not null&&actual!=expected){var node=value[actual];value.Remove(actual);value.Add(expected,node);}}
  // CAMPO FORA DA LISTA SAI, e isto nao e zelo: a entidade OData do SAP tem forma FIXA e recusa
  // propriedade desconhecida. Em 07/11/2026 o Guardian passou a mandar "Ambiente" dentro de
  // to_Pesagem - campo NOSSO, para a devolutiva saber a qual ambiente responder - e o SAP
  // respondeu 400 com "Property 'Ambiente' is invalid". Ate aqui o Names so normalizava caixa e
  // barrava duplicata, entao tudo o que o Guardian acrescentasse ao payload dele viajava para o
  // SAP e derrubava a perna final do fluxo.
  //
  // Esta lista e o CONTRATO do que nos enviamos. O Guardian pode crescer o payload dele a
  // vontade; o que vai ao SAP continua sendo exatamente o que esta declarado.
  foreach(var extra in value.Select(p=>p.Key).Where(k=>!names.Contains(k,StringComparer.Ordinal)).ToArray())
   value.Remove(extra);
 }
 static string Text(JsonNode? n)=>n is null?"":n.GetValueKind()==JsonValueKind.String?n.GetValue<string>():throw Bad("SAP_TEXT_REQUIRED");
 static string Scalar(JsonNode? n)=>n is null?"":n.GetValueKind()==JsonValueKind.String?n.GetValue<string>():n.GetValueKind()==JsonValueKind.Number?n.ToJsonString():throw Bad("SAP_SCALAR_REQUIRED");
 // SAP requires E/S: preserve Guardian direction; legacy numeric aliases resolve through the existing contract.
 static string SapWeighingType(JsonNode? node)=>AcmSapWeighingDirection.ToSap(Scalar(node))
  ??throw Bad("SAP_WEIGHING_TYPE_INVALID");
 // Only the outbound SAP identity is padded; the stored Guardian document and receipt ID stay original.
 static string SapWeighingId(JsonNode? node)
 {var id=Identifier(node,"IdPesagem",true);if(id.Length>10)throw Bad("SAP_WEIGHING_ID_LENGTH_INVALID");return id.PadLeft(10,'0');}
 static string Identifier(JsonNode? node,string field,bool required)
 {var text=Scalar(node);if((required&&text.Length==0)||text.Length>30||!text.All(char.IsAsciiDigit))throw Bad("SAP_IDENTIFIER_INVALID_"+field.ToUpperInvariant());return text;}
 // Extend only the current BP projection. Keep numeric and historical wire bytes unchanged.
 static string GuardianIdentifier(JsonNode? node,string field,bool required)
 {
  var value=Scalar(node);
  if(value.All(char.IsAsciiDigit))return Identifier(node,field,required);
  if(!ToledoBusinessPartnerCode.IsValid(value))throw Bad("SAP_IDENTIFIER_INVALID_"+field.ToUpperInvariant());
  return value;
 }
 // SAP-only projection; never shorten or edit the stored Guardian user/document.
 static string SapWeighingUser(string value)=>SapTextPrefix(value,15);
 // SAP CHAR limits apply only after supplier enrichment, on the outbound projection.
 // Preserve spacing/case and never split a UTF-16 surrogate pair at the boundary.
 static string SapTextPrefix(string value,int limit)
 {if(value.Length<=limit)return value;return value[..(char.IsHighSurrogate(value[limit-1])?limit-1:limit)];}
 static void LimitSapName(JsonObject record,string field,int limit)
 {if(record.TryGetPropertyValue(field,out var node)&&node is not null){var value=Text(node);if(value.Length>limit)record[field]=SapTextPrefix(value,limit);}}
 static void NormalizeDecimalField(JsonObject value,string field)
 {
  if(!value.TryGetPropertyValue(field,out var node))return;
  var normalized=NormalizeDecimalText(Scalar(node));
  if(node?.GetValueKind()==JsonValueKind.String)value[field]=normalized;
 }
 // Comma is a decimal separator, never a grouping separator. No mixed separators or rounding.
 static string NormalizeDecimalText(string value)
 {
  var normalized=value.Replace(',','.');
  if(normalized.Length>128||!Regex.IsMatch(normalized,@"\A[0-9]+(?:\.[0-9]+)?\z",RegexOptions.CultureInvariant)||
   !decimal.TryParse(normalized,NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var number))throw Bad("SAP_DECIMAL_INVALID");
  var dot=normalized.IndexOf('.');var scale=dot<0?0:normalized.Length-dot-1;
  var coefficient=BigInteger.Parse(normalized.Replace(".","",StringComparison.Ordinal),CultureInfo.InvariantCulture);
  var bits=decimal.GetBits(number);var parsed=(BigInteger)(uint)bits[0]+((BigInteger)(uint)bits[1]<<32)+((BigInteger)(uint)bits[2]<<64);
  if(coefficient*BigInteger.Pow(10,(bits[3]>>16)&0x7f)!=parsed*BigInteger.Pow(10,scale))throw Bad("SAP_DECIMAL_INVALID");
  return normalized;
 }
 static decimal Decimal(string value)
 {if(!decimal.TryParse(value,NumberStyles.AllowLeadingSign|NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var n))throw Bad("SAP_QUALITY_NUMBER_INVALID");return n;}
 static long Date(string value,string? zone)
 {
  var match=Regex.Match(value,@"\A/Date\((-?[0-9]{1,16})\)/\z",RegexOptions.CultureInvariant);
  if(match.Success&&long.TryParse(match.Groups[1].Value,NumberStyles.AllowLeadingSign,CultureInfo.InvariantCulture,out var ms))
  {try{_ = DateTimeOffset.FromUnixTimeMilliseconds(ms);return ms;}catch{throw Bad("SAP_DATE_OUT_OF_RANGE");}}
  if(string.IsNullOrWhiteSpace(zone))throw Bad("SAP_WEIGHING_TIMEZONE_REQUIRED");
  if(!DateTime.TryParseExact(value,new[]{"MM/dd/yyyy hh:mm:ss tt","M/d/yyyy h:mm:ss tt","dd/MM/yyyy HH:mm:ss"},CultureInfo.InvariantCulture,DateTimeStyles.None,out var local))throw Bad("SAP_WEIGHING_DATE_INVALID");
  var tz=TimeZoneInfo.FindSystemTimeZoneById(zone);local=DateTime.SpecifyKind(local,DateTimeKind.Unspecified);
  if(tz.IsAmbiguousTime(local)||tz.IsInvalidTime(local))throw Bad("SAP_WEIGHING_DATE_AMBIGUOUS");
  return new DateTimeOffset(TimeZoneInfo.ConvertTimeToUtc(local,tz)).ToUnixTimeMilliseconds();
 }
 static ToledoSapPayloadException Bad(string code)=>new(code);
}
