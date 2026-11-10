using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using FugaTES.Aplicacao.CasosDeUso.Recebimento;
using FugaTES.Aplicacao.Servicos.Recebimento;
using FugaTES.Callback.Http;
using FugaTES.Integracao.SAP.Configuracao;
using FugaTES.Integracao.SAP.Http;
namespace FugaTES.Testes;

// Synthetic documents and transports only; no real receipt is replayed.
public sealed class ToledoAlphanumericDeliveryTests
{
 static string Raw(string? delivery="FU000004",string owner="FU000004")
 {
  var node=JsonNode.Parse(ToledoDeliveryBpAdmissionTests.Payload(delivery))!;
  node["TipoPesagem"]="E";node["IdAgendamento"]="ACM-SYNTHETIC";node["UsuarioPesagem"]="operador.sintetico.longo";
  node["Observacao"]="SYNTHETIC OFFLINE ALPHANUMERIC TEST";node["PesoBruto"]="40000,0";
  var item=node["to_Pesagem"]![0]!;item["IdParceiro"]=owner;item["ChaveAcessoNFe"]=new string('0',43)+"1";
  return node.ToJsonString();
 }
 sealed class Supplier:IToledoSupplierLookup
 {
  public int Calls;public ToledoSupplierStatus Status=ToledoSupplierStatus.Found;public string? Override;
  // "2" = pessoa juridica. Obrigatorio na prova V2 desde 10/11/2026.
  public string Category="2";
  public Task<ToledoSupplierResult> FindAsync(string code,CancellationToken ct)
  {Calls++;return Task.FromResult(new ToledoSupplierResult(Status,Override??code,Override??code,"SAP SYNTHETIC SUPPLIER","Z001",200,new string('A',64),Category));}
 }
 [Theory][InlineData("FU000004")][InlineData("fu000004")][InlineData("0FU000004")]
 public async Task Explicit_alphanumeric_delivery_passes_DTO_lookup_and_proof_without_rewriting(string code)
 {
  var raw=Raw(code);using var j=JsonDocument.Parse(raw);var dto=ToledoPesagemCallbackDto.Deserializar(j.RootElement);
  var lookup=new Supplier();var store=new ToledoDeliveryBpAdmissionTests.Store();
  var receipt=await new RegistrarPesagemToledoCasoDeUso(store,lookup).ExecutarAsync(dto.Mapear() with{OrigemAutenticada="SYNTHETIC_OFFLINE"},default);
  Assert.Equal(1,lookup.Calls);Assert.Equal(1,store.Writes);Assert.NotEqual(Guid.Empty,receipt.ReciboId);Assert.Equal(raw,store.Last!.DocumentoJson);
  var projected=JsonNode.Parse(ToledoDeliveryPartners.Apply(raw,store.Last.DeliveryPartners))!;
  Assert.Equal(code,projected["to_Pesagem"]![0]!["IdParceiroEntrega"]!.ToString());Assert.Equal("SAP SYNTHETIC SUPPLIER",projected["to_Pesagem"]![0]!["ParceiroEntregaNome"]!.ToString());
 }
 [Theory][InlineData(null)][InlineData("")][InlineData(" ")][InlineData("0")][InlineData("0000000000")]
 public async Task Blank_zero_or_missing_delivery_copies_alphanumeric_owner_without_lookup(string? code)
 {
  var raw=Raw(code);using var j=JsonDocument.Parse(raw);var dto=ToledoPesagemCallbackDto.Deserializar(j.RootElement);var lookup=new Supplier();var store=new ToledoDeliveryBpAdmissionTests.Store();
  await new RegistrarPesagemToledoCasoDeUso(store,lookup).ExecutarAsync(dto.Mapear() with{OrigemAutenticada="SYNTHETIC_OFFLINE"},default);
  Assert.Equal(0,lookup.Calls);Assert.Equal(1,store.Writes);var item=JsonNode.Parse(ToledoDeliveryPartners.Apply(raw,store.Last!.DeliveryPartners))!["to_Pesagem"]![0]!;
  Assert.Equal("FU000004",item["IdParceiroEntrega"]!.ToString());Assert.Equal("SYNTHETIC ORIGINAL PARTNER",item["ParceiroEntregaNome"]!.ToString());Assert.Equal(raw,store.Last.DocumentoJson);
 }
 [Theory][InlineData("FU 000004")][InlineData(" FU000004")][InlineData("FÜ000004")][InlineData("FU/00004")][InlineData("-FU00004")][InlineData("FU000000001")][InlineData("FU'00004")]
 public async Task Invalid_delivery_never_reaches_lookup_or_storage(string code)
 {
  var lookup=new Supplier();var store=new ToledoDeliveryBpAdmissionTests.Store();
  var ex=await Assert.ThrowsAnyAsync<Exception>(async()=>{using var j=JsonDocument.Parse(Raw(code));await new RegistrarPesagemToledoCasoDeUso(store,lookup).ExecutarAsync(ToledoPesagemCallbackDto.Deserializar(j.RootElement).Mapear() with{OrigemAutenticada="SYNTHETIC_OFFLINE"},default);});
  Assert.True(ex is ArgumentException or ToledoDeliveryPartnerException);Assert.Equal(0,lookup.Calls);Assert.Equal(0,store.Writes);
 }
 [Theory][InlineData(ToledoSupplierStatus.NotFound,422)][InlineData(ToledoSupplierStatus.NotSupplier,422)][InlineData(ToledoSupplierStatus.Blocked,422)][InlineData(ToledoSupplierStatus.Unavailable,503)][InlineData(ToledoSupplierStatus.InvalidResponse,502)]
 public async Task Alphanumeric_BP_still_requires_active_supplier_proof(ToledoSupplierStatus status,int http)
 {
  using var j=JsonDocument.Parse(Raw());var store=new ToledoDeliveryBpAdmissionTests.Store();var lookup=new Supplier{Status=status};
  var error=await Assert.ThrowsAsync<ToledoDeliveryPartnerException>(()=>new RegistrarPesagemToledoCasoDeUso(store,lookup).ExecutarAsync(ToledoPesagemCallbackDto.Deserializar(j.RootElement).Mapear() with{OrigemAutenticada="SYNTHETIC_OFFLINE"},default));
  Assert.Equal(http,error.HttpStatus);Assert.Equal(1,lookup.Calls);Assert.Equal(0,store.Writes);
 }
 [Theory][InlineData("fu000004")][InlineData("00FU000004")][InlineData("FU000005")]
 public async Task Different_or_padded_alphanumeric_identity_is_not_accepted(string wrong)
 {await Assert.ThrowsAsync<ToledoDeliveryPartnerException>(()=>ToledoDeliveryPartners.ValidateAsync(Raw(),new Supplier{Override=wrong},default));}
 [Fact] public async Task Committed_identical_alpha_receipt_reuses_frozen_proof_without_lookup()
 {
  using var j=JsonDocument.Parse(Raw());var store=new ToledoDeliveryBpAdmissionTests.Store{Existing=true};var lookup=new Supplier{Status=ToledoSupplierStatus.Unavailable};
  var result=await new RegistrarPesagemToledoCasoDeUso(store,lookup).ExecutarAsync(ToledoPesagemCallbackDto.Deserializar(j.RootElement).Mapear() with{OrigemAutenticada="SYNTHETIC_OFFLINE"},default);
  Assert.True(result.Idempotente);Assert.Equal(0,lookup.Calls);Assert.Null(store.Last!.DeliveryPartners);
 }
 sealed class Wire(string code):HttpMessageHandler
 {
  public readonly List<HttpRequestMessage> Requests=[];
  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage req,CancellationToken ct)
  {
   Assert.Equal("sap.invalid",req.RequestUri!.Host);Assert.Equal(HttpMethod.Get,req.Method);Requests.Add(req);
   var body=JsonNode.Parse(ToledoDeliveryPartnerTests.Response)!;var bp=body["d"]!["results"]![0]!;bp["BusinessPartner"]=code;bp["to_Supplier"]!["Supplier"]=code;
   return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK){Content=new StringContent(body.ToJsonString())});
  }
 }
 [Theory][InlineData("FU000004","110")][InlineData("FU000004","120")][InlineData("0FU000004","120")][InlineData("fu000004","120")]
 public async Task OData_GET_uses_exact_alpha_key_without_numeric_padding(string code,string client)
 {
  var wire=new Wire(code);using var http=new HttpClient(wire);var lookup=new ToledoSupplierSapLookup(new(http,new OpcoesSap{BaseUrl=new("https://sap.invalid"),SapClient=client,Timeout=TimeSpan.FromSeconds(1)},new ToledoDeliveryPartnerTests.Auth(),new CookieContainer()));
  var result=await lookup.FindAsync(code,default);Assert.Equal(ToledoSupplierStatus.Found,result.Status);
  var req=Assert.Single(wire.Requests);var query=Uri.UnescapeDataString(req.RequestUri!.Query);
  Assert.Contains("sap-client="+client,query);Assert.Contains("$filter=BusinessPartner eq '"+code+"'",query);Assert.DoesNotContain(" or ",query);Assert.Contains("$expand=to_Supplier",query);
  Assert.False(req.Headers.Contains("Cookie"));Assert.False(req.Headers.Contains("X-CSRF-Token"));Assert.Null(req.Content);
 }
 [Fact] public async Task Full_payload_keeps_authoritative_alphanumeric_owner_and_original_delivery()
 {
  var raw=Raw("FU000004","FU000005");var proof=await ToledoDeliveryPartners.ValidateAsync(raw,new Supplier(),default);
  var doc=new DocumentoToledoSap(Guid.NewGuid(),"3011","900003",raw,RegistrarPesagemToledoCasoDeUso.Fingerprint(raw),true,false){DeliveryPartners=proof,RecebidoEm=ToledoSapPartnerFixture.Received,ContratosSap=[ToledoSapPartnerFixture.Source(partner:"FU000006")]};
  var p=ToledoSapODataPayload.Prepare(doc,new("America/Sao_Paulo"));using var j=JsonDocument.Parse(p.Json);var item=j.RootElement.GetProperty("to_Pesagem")[0];
  // A REGRA DO PJ DE 10/11/2026 vale para codigo alfanumerico igual: o parceiro de entrega
  // FU000004 difere do IdParceiro do documento (FU000005) e foi validado no SAP como pessoa
  // juridica, entao ele vence - e o dono do contrato (FU000006) nao chega ao SAP. O nome acompanha
  // o codigo, porque codigo novo com nome antigo seria inconsistencia gravada no documento.
  Assert.Equal("FU000004",item.GetProperty("IdParceiro").GetString());Assert.Equal("SAP SYNTHETIC SUPPLIER",item.GetProperty("ParceiroNome").GetString());
  Assert.Equal("FU000004",item.GetProperty("IdParceiroEntrega").GetString());Assert.Equal("SAP SYNTHETIC SUPPLIER",item.GetProperty("ParceiroEntregaNome").GetString());Assert.True(Assert.Single(p.ParceirosContrato).Valido);
  // O dono do contrato segue resolvido e auditado, mesmo nao sendo o projetado.
  Assert.Equal("FU000006",p.ParceirosContrato[0].IdParceiroSap);
  Assert.Equal("",j.RootElement.GetProperty("IdAgendamento").GetString());Assert.Equal("E",j.RootElement.GetProperty("TipoPesagem").GetString());Assert.Equal("0000900003",p.IdPesagem);Assert.Equal("40000.0",j.RootElement.GetProperty("PesoBruto").GetString());Assert.Equal(raw,doc.DocumentoJson);
 }
 [Fact] public async Task Full_payload_default_keeps_Guardian_alpha_delivery_when_SAP_owner_differs()
 {
  var raw=Raw("0");var proof=await ToledoDeliveryPartners.ValidateAsync(raw,null,default);var doc=new DocumentoToledoSap(Guid.NewGuid(),"3011","900003",raw,RegistrarPesagemToledoCasoDeUso.Fingerprint(raw),true,false){DeliveryPartners=proof,RecebidoEm=ToledoSapPartnerFixture.Received,ContratosSap=[ToledoSapPartnerFixture.Source(partner:"FU000006")]};
  var p=ToledoSapODataPayload.Prepare(doc,new("America/Sao_Paulo"));using var j=JsonDocument.Parse(p.Json);var item=j.RootElement.GetProperty("to_Pesagem")[0];
  Assert.Equal("FU000006",item.GetProperty("IdParceiro").GetString());Assert.Equal("FU000004",item.GetProperty("IdParceiroEntrega").GetString());Assert.Equal("SYNTHETIC ORIGINAL PARTNER",item.GetProperty("ParceiroEntregaNome").GetString());
 }
 [Theory][InlineData("IdParceiro")][InlineData("IdParceiroEntrega")]
 public void DTO_rejects_trailing_control_characters_in_either_partner(string field)
 {
  var root=JsonNode.Parse(Raw())!;root["to_Pesagem"]![0]![field]="FU000004\n";using var j=JsonDocument.Parse(root.ToJsonString());
  Assert.Equal(field,Assert.Throws<ArgumentException>(()=>ToledoPesagemCallbackDto.Deserializar(j.RootElement)).ParamName);
 }
 [Theory][InlineData("FU00000004")][InlineData("FU.4")][InlineData("FU-4")][InlineData("FU_4")]
 public async Task Documented_character_shape_and_ten_character_boundary_are_supported(string code)
 {
  var raw=Raw(code);using var j=JsonDocument.Parse(raw);_=ToledoPesagemCallbackDto.Deserializar(j.RootElement);
  var proof=await ToledoDeliveryPartners.ValidateAsync(raw,new Supplier(),default);Assert.Equal(code,proof.Items.Single().Code);
 }
 [Theory][InlineData("")][InlineData("0")][InlineData("0000")][InlineData("FU'00004")][InlineData("FU/00004")][InlineData("FÜ000004")][InlineData("FU000000001")]
 public async Task Invalid_lookup_key_does_not_open_HTTP(string code)
 {
  var wire=new Wire("FU000004");using var http=new HttpClient(wire);var lookup=new ToledoSupplierSapLookup(new(http,new OpcoesSap{BaseUrl=new("https://sap.invalid"),SapClient="120",Timeout=TimeSpan.FromSeconds(1)},new ToledoDeliveryPartnerTests.Auth(),new CookieContainer()));
  Assert.Equal(ToledoSupplierStatus.InvalidResponse,(await lookup.FindAsync(code,default)).Status);Assert.Empty(wire.Requests);
 }
 [Fact] public async Task Audit_readback_accepts_alpha_contract_proof_and_refuses_tampered_binding()
 {
  var raw=Raw();var delivery=await ToledoDeliveryPartners.ValidateAsync(raw,new Supplier(),default);
  var doc=new DocumentoToledoSap(Guid.NewGuid(),"3011","900003",raw,RegistrarPesagemToledoCasoDeUso.Fingerprint(raw),true,false){DeliveryPartners=delivery,RecebidoEm=ToledoSapPartnerFixture.Received,ContratosSap=[ToledoSapPartnerFixture.Source(partner:"FU000006")]};
  var payload=ToledoSapODataPayload.Prepare(doc,new("America/Sao_Paulo"));
  var reproduced=ToledoSapODataPayload.ReproduceAudited(raw,new("America/Sao_Paulo"),payload.Sha256,ToledoSapPreparedPayload.Version,payload.ParceirosContrato,ToledoSapContractPartners.Version,delivery);
  Assert.NotNull(reproduced);Assert.Equal(payload.Json,reproduced.Value.Payload.Json);
  var tampered=payload.ParceirosContrato[0] with{IdParceiroSap="FU000007"};
  Assert.Null(ToledoSapODataPayload.ReproduceAudited(raw,new("America/Sao_Paulo"),payload.Sha256,ToledoSapPreparedPayload.Version,[tampered],ToledoSapContractPartners.Version,delivery));
  var plan=new PlanoEnvioToledoSap(payload.Sha256,ToledoSapPreparedPayload.Version,payload.EpochMilliseconds){DeliveryPartners=delivery,ParceirosVersao=ToledoSapContractPartners.Version,ParceirosContrato=payload.ParceirosContrato};
  var parsed=FugaTES.Persistencia.Consultas.RecebimentosToledo.RecebimentosToledoPostgreSqlReadRepository.ParseSapJsonEvento(Guid.NewGuid(),"toledo_sap_documento_preparado",Guid.NewGuid(),DateTimeOffset.UtcNow,JsonSerializer.Serialize(plan));
  Assert.True(parsed.Valido);Assert.Equal("FU000006",parsed.ParceirosContrato.Single().IdParceiroSap);
 }
 [Theory][InlineData("0")][InlineData("0000")]
 public async Task Historical_numeric_zero_owner_proof_remains_readable_but_does_not_authorize_new_dispatch(string owner)
 {
  var raw=Raw("90000011",owner);var delivery=await ToledoDeliveryPartners.ValidateAsync(raw,new Supplier(),default);
  var projected=ToledoDeliveryPartners.Apply(raw,delivery);var historical=ToledoSapODataPayload.Prepare(projected,new("America/Sao_Paulo"));
  using var j=JsonDocument.Parse(raw);var first=j.RootElement.GetProperty("to_Pesagem")[0];
  var proof=new ToledoSapParceiroAuditado(first.GetProperty("Indice").GetInt32(),first.GetProperty("ContratoACM").GetString()!,first.GetProperty("ContratoACM").GetString()!,"3011",j.RootElement.GetProperty("Material").GetString()!,owner,Guid.NewGuid(),1,new string('A',64));
  var reproduced=ToledoSapODataPayload.ReproduceAudited(raw,new("America/Sao_Paulo"),historical.Sha256,ToledoSapPreparedPayload.Version,[proof],ToledoSapContractPartners.Version,delivery);
  Assert.NotNull(reproduced);Assert.Equal(historical.Json,reproduced.Value.Payload.Json);
  var doc=new DocumentoToledoSap(Guid.NewGuid(),"3011","900003",raw,RegistrarPesagemToledoCasoDeUso.Fingerprint(raw),true,false){DeliveryPartners=delivery,RecebidoEm=ToledoSapPartnerFixture.Received,ContratosSap=[ToledoSapPartnerFixture.Source(partner:owner)]};
  Assert.Equal("SAP_CONTRACT_PARTNER_INVALID",Assert.Throws<ToledoSapContractPartnerException>(()=>ToledoSapODataPayload.Prepare(doc,new("America/Sao_Paulo"))).Code);
 }
 [Theory]
 [InlineData("FU000004","FU000004",true)][InlineData("0FU000004","FU000004",false)]
 [InlineData("FU000004","0FU000004",false)][InlineData("0FU000004","0FU000004",true)]
 [InlineData("FU000004","fu000004",false)][InlineData("0002000001","2000001",true)]
 [InlineData("0","0000",false)][InlineData("0000","FU000004",false)]
 public void H4_partner_identity_never_strips_zeros_from_an_alphanumeric_code(string contract,string weighing,bool same)
 {Assert.Equal(same,FugaTES.Persistencia.Recebimento.RegistroPesagemToledoPostgreSql.MesmoIdentificador(contract,weighing));}
 [Fact] public void H4_query_limits_zero_normalization_to_numeric_partner_pairs()
 {
  var field=typeof(FugaTES.Persistencia.Recebimento.RegistroPesagemToledoPostgreSql).GetField("H4Sql",System.Reflection.BindingFlags.NonPublic|System.Reflection.BindingFlags.Static)!;
  var sql=(string)field.GetRawConstantValue()!;
  // Query contract only; PostgreSQL execution is deliberately outside this offline test.
  Assert.Contains("case when",sql,StringComparison.OrdinalIgnoreCase);
  Assert.Contains("(v.payload_contrato->>'IdParceiro') !~ '[^0-9]'",sql,StringComparison.Ordinal);
  Assert.Contains("@parceiro !~ '[^0-9]'",sql,StringComparison.Ordinal);
  Assert.Contains("else (v.payload_contrato->>'IdParceiro') = @parceiro",sql,StringComparison.Ordinal);
 }
 [Fact] public void Numeric_payload_hash_is_unchanged_from_before_patch()
 {
  var raw=ToledoDeliveryBpAdmissionTests.Payload();var doc=ToledoSapPartnerFixture.Bind(new(Guid.NewGuid(),"3011","900003",raw,RegistrarPesagemToledoCasoDeUso.Fingerprint(raw),true,false));
  // OS BYTES DO PAYLOAD MUDARAM EM 10/11/2026, e esta e a unica mudanca esperada neste hash.
  //
  // Anterior: 9FB1F3DA79BE03F941968BFC3DECE09770E5CFA26DCF5E32257FDD591C277DAE
  //
  // Causa: a regra do PJ pedida pelo operador. Neste payload o parceiro de entrega difere do
  // IdParceiro do documento e e validado no SAP como pessoa juridica, entao ele passou a vencer e
  // o IdParceiro (com o ParceiroNome) foi reescrito. O proposito deste teste nao mudou - ele
  // continua travando os bytes exatos que vao ao SAP, para que a PROXIMA mudanca nao intencional
  // seja pega. Atualizar o numero sem dizer por que seria tirar a tranca.
  var hash=ToledoSapODataPayload.Prepare(doc,new("America/Sao_Paulo")).Sha256;Assert.True(hash=="A7A1F38DCA35DFEE92C586D26B8CD3215A1A8491C22186BC173EC5F029BE9504",hash);
 }
}
