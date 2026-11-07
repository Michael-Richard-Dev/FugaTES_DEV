using System.Text;
using FugaTES.Aplicacao.Servicos.Recebimento;
namespace FugaTES.Integracao.SAP.Http;

// One controlled delivery, with a read-before-write check. Never retries a POST.
public sealed class DocumentoToledoSapGateway(SapODataHttpExecutor executor,ToledoSapPayloadOptions? payloadOptions=null) : IDocumentoToledoSapGateway
{
    public const string ResourcePath="/sap/opu/odata/sap/ZUI_ACM_RECPESAGEM/ReceberPesagem";
    public async Task<RetornoToledoSap> EnviarOriginalAsync(DocumentoToledoSap document,Func<PlanoEnvioToledoSap,CancellationToken,Task<bool>> autorizarPost,CancellationToken ct)
    {
        if(!document.Valido())return new(ResultadoToledoSapCodigo.PreEnvioBloqueado,null,false);
        ToledoSapPreparedPayload prepared;Uri uri;string csrf;
        try
        {
            prepared=ToledoSapODataPayload.Prepare(document,payloadOptions??new());
            uri=executor.ConstruirUri(ResourcePath);
            if(uri.Scheme!="https"||uri.UserInfo.Length!=0)return new(ResultadoToledoSapCodigo.PreEnvioBloqueado,null,false);
            // Check canonical SAP ID, original Guardian ID and unpadded legacy alias before any POST.
            // Cover every zero-width alias up to10 digits; a legacy match requires reconciliation, never another creation.
            var numeric=prepared.IdPesagem.TrimStart('0');if(numeric.Length==0)numeric="0";
            var zeroAliases=Enumerable.Range(numeric.Length,11-numeric.Length).Select(width=>numeric.PadLeft(width,'0'));
            foreach(var id in new[]{prepared.IdPesagem,document.IdPesagem,numeric}.Concat(zeroAliases).Distinct(StringComparer.Ordinal))
            {
                var check=executor.ConstruirUri(ResourcePath+$"(IdPesagem='{id}',SistemaBalanca='Toledo',Centro='{prepared.Centro}')","$expand=to_Pesagem,to_QualidPes");
                var existing=await executor.ObterAtomAsync(check,ct);
                if((int)existing.Status==200)
                {
                    var proof=id==prepared.IdPesagem?ToledoSapAtomReceipt.Validate(existing.Body,prepared,uri):null;
                    return proof is not null?Confirmed(ResultadoToledoSapCodigo.RecebimentoJaConfirmadoSap,200,false,proof,prepared):
                        new(ResultadoToledoSapCodigo.RegistroSapExistenteDivergente,200,false){DetailCode="SAP_EXISTING_ENTITY_REQUIRES_RECONCILIATION",RequestSha256=prepared.Sha256,PayloadVersion=ToledoSapPreparedPayload.Version};
                }
                // An HTML/proxy 404, failed lookup or malformed response is NOT absence proof.
                if((int)existing.Status!=404)
                    return new(ResultadoToledoSapCodigo.FalhaAntesDoPost,(int)existing.Status,false){DetailCode="SAP_EXISTENCE_NOT_VERIFIED"};
                var filter=Uri.EscapeDataString($"IdPesagem eq '{id}' and SistemaBalanca eq 'Toledo' and Centro eq '{prepared.Centro}'");
                var collection=await executor.ObterAtomAsync(executor.ConstruirUri(ResourcePath,$"$filter={filter}&$inlinecount=allpages&$top=2"),ct);
                if((int)collection.Status!=200||!ToledoSapAtomReceipt.ProvesEmptyCollection(collection.Body,uri))
                    return new(ResultadoToledoSapCodigo.FalhaAntesDoPost,(int)collection.Status,false){DetailCode="SAP_EXISTENCE_NOT_VERIFIED"};
            }
            csrf=await executor.ObterTokenCsrfAsync(executor.ConstruirUri("/sap/opu/odata/sap/ZUI_ACM_RECPESAGEM/"),ct);
        }
        catch(ToledoDeliveryPartnerException e){return new(ResultadoToledoSapCodigo.PreEnvioBloqueado,null,false){DetailCode=e.Code};}
        catch(ToledoSapContractPartnerException e){return new(ResultadoToledoSapCodigo.PreEnvioBloqueado,null,false){DetailCode=e.Code};}
        catch(ToledoSapPayloadException e){return new(ResultadoToledoSapCodigo.PreEnvioBloqueado,null,false){DetailCode=e.Code};}
        catch(SapHttpStatusException e){return new(ResultadoToledoSapCodigo.FalhaAntesDoPost,(int)e.StatusCode,false);}
        // O TIPO DA EXCECAO VAI NO DetailCode, que ja e gravado no diagnostico da auditoria.
        //
        // Este catch era vazio e devolvia FalhaAntesDoPost com httpStatus, detailCode e tudo mais
        // em nulo: a pesagem aparecia na tela como "Falha / acao manual" e NADA dizia o motivo.
        // Ele cobre o bloco inteiro - preparo do payload, consulta previa ao SAP e token CSRF -,
        // entao "falhou antes do post" podia ser rede, TLS, autenticacao ou configuracao, e nao
        // havia como distinguir. Em 07/11/2026 isso travou o ultimo trecho do fluxo do QAS120.
        //
        // So o NOME do tipo, e do interno quando ha: basta para separar HttpRequestException de
        // AuthenticationException ou TaskCanceledException, e nao arrasta mensagem que possa
        // trazer url, usuario ou cabecalho para dentro do registro.
        catch(Exception e)
        {
            var tipo=e.InnerException is {} dentro?$"{e.GetType().Name}/{dentro.GetType().Name}":e.GetType().Name;
            return new(ResultadoToledoSapCodigo.FalhaAntesDoPost,null,false){DetailCode=$"EXCECAO_{tipo}"};
        }
        try
        {
            ct.ThrowIfCancellationRequested();
            if(!await autorizarPost(new(prepared.Sha256,ToledoSapPreparedPayload.Version,prepared.EpochMilliseconds){DeliveryPartners=prepared.DeliveryPartners,ParceirosVersao=ToledoSapContractPartners.Version,ParceirosContrato=prepared.ParceirosContrato},ct))return new(ResultadoToledoSapCodigo.FalhaAntesDoPost,null,false);
            ct.ThrowIfCancellationRequested();
            using var content=new StringContent(prepared.Json,Encoding.UTF8,"application/json");
            var response=await executor.EnviarAtomComCsrfAsync(HttpMethod.Post,uri,content,csrf,null,ct);
            var code=(int)response.Status;
            var proof=code==201?ToledoSapAtomReceipt.Validate(response.Body,prepared,uri):null;
            if(proof is not null)return Confirmed(ResultadoToledoSapCodigo.RecebimentoConfirmadoSap,code,true,proof,prepared);
            var result=code is >=200 and <300?ResultadoToledoSapCodigo.AceiteHttpSemConfirmacaoEmpresarial:
                code is >=400 and <500&&code is not(408 or 429)?ResultadoToledoSapCodigo.RejeicaoHttp:ResultadoToledoSapCodigo.ResultadoIndeterminado;
            // A MENSAGEM DO SAP VAI JUNTO. Ela estava aqui, em response.Body, e era descartada:
            // o registro dizia "RejeicaoHttp 400" e mais nada, entao sabia-se QUE o SAP recusou e
            // nunca POR QUE. Quarto ponto cego do mesmo tipo em 07/11/2026.
            //
            // E texto de erro de validacao do SAP - nao credencial, nao cabecalho, nao corpo
            // inteiro: so o <message> (ou error.message.value), normalizado e cortado em 300.
            return new(result,code,true){RequestSha256=prepared.Sha256,PayloadVersion=ToledoSapPreparedPayload.Version,
                DetailCode=MensagemSap(response.Body)};
        }
        catch{return new(ResultadoToledoSapCodigo.ResultadoIndeterminado,null,true){RequestSha256=prepared.Sha256,PayloadVersion=ToledoSapPreparedPayload.Version};}
    }
    /// <summary>
    /// A mensagem de erro que o SAP devolveu, curta e sem nada em volta.
    ///
    /// O OData do SAP devolve o erro em XML (&lt;message&gt;) ou em JSON (error.message.value).
    /// Procura os dois, cai no corpo cru quando nenhum casa, normaliza espaco e corta em 300 -
    /// o suficiente para "parceiro X nao cadastrado" e curto demais para arrastar um documento.
    /// </summary>
    public static string? MensagemSap(string? body)
    {
        if(string.IsNullOrWhiteSpace(body))return null;
        const System.Text.RegularExpressions.RegexOptions o=
            System.Text.RegularExpressions.RegexOptions.Singleline|System.Text.RegularExpressions.RegexOptions.IgnoreCase;
        var xml=System.Text.RegularExpressions.Regex.Match(body,"<message[^>]*>(.*?)</message>",o);
        var json=System.Text.RegularExpressions.Regex.Match(body,"\"message\"\\s*:\\s*\\{[^}]*?\"value\"\\s*:\\s*\"(.*?)\"",o);
        var texto=xml.Success?xml.Groups[1].Value:json.Success?json.Groups[1].Value:body;
        texto=System.Text.RegularExpressions.Regex.Replace(texto,"\\s+"," ").Trim();
        if(texto.Length==0)return null;
        return texto.Length<=300?texto:texto[..300];
    }

    static RetornoToledoSap Confirmed(ResultadoToledoSapCodigo code,int status,bool sent,ToledoSapAtomConfirmation proof,ToledoSapPreparedPayload prepared)
        =>new(code,status,sent){EntityId=proof.EntityId,RequestSha256=prepared.Sha256,ResponseSha256=proof.ResponseSha256,PayloadVersion=ToledoSapPreparedPayload.Version};
}
