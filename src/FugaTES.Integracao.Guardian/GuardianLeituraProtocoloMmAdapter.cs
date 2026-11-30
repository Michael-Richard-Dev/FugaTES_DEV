using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using FugaTES.Aplicacao.Contratos.Guardian;
using FugaTES.Aplicacao.Servicos.Mm;
namespace FugaTES.Integracao.Guardian;

/// <summary>
/// Le UM protocolo de pre-cadastro, por id, para a conciliacao do MM.
///
/// GET /api/v1/Guardian/ProtocoloPreCadastro/{id}?idAssinatura=N. Nada mais: sem POST, sem PUT,
/// sem DELETE, e o handler abaixo recusa qualquer outra coisa antes de sair da maquina.
///
/// A DISTINCAO QUE ESTE ADAPTADOR EXISTE PARA MANTER: 404 devolve null - o protocolo nao existe -
/// e QUALQUER outra impossibilidade de ler LANCA. Nao ha um terceiro caminho, e nao ha "devolver
/// null quando deu errado". Em 30/11/2026, um catch que transformava a causa num rotulo generico
/// escondeu por semanas, em tres ambientes, um 42501 que impedia o MM de gravar desfecho; a licao
/// e que leitura falhada e um fato diferente de ausencia, e tratar as duas igual autoriza
/// conciliacao sobre nada.
/// </summary>
public sealed class GuardianLeituraProtocoloMmAdapter(HttpClient http,GuardianHttpOptions options,GuardianTokenClient tokens,int idAssinatura):ILeituraProtocoloMmGuardian
{
    public async Task<ProtocoloMmLido?> ConsultarAsync(long protocoloId,CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if(protocoloId<=0||idAssinatura<=0)throw new GuardianHttpException("MM_PROTOCOL_READ_PROFILE_INVALID");
        if(options.BaseUrl is not{IsAbsoluteUri:true,Scheme:"https"} origin
           ||origin.GetLeftPart(UriPartial.Authority)!="https://guardian.cloudprix.com.br"
           ||origin.UserInfo.Length!=0||origin.AbsolutePath!="/")
            throw new GuardianHttpException("MM_PROTOCOL_READ_PROFILE_INVALID");

        var endpoint=new Uri(origin,"/api/v1/Guardian/ProtocoloPreCadastro/"
            +protocoloId.ToString(CultureInfo.InvariantCulture)
            +"?idAssinatura="+idAssinatura.ToString(CultureInfo.InvariantCulture));

        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(options.Timeout<TimeSpan.FromSeconds(20)?options.Timeout:TimeSpan.FromSeconds(20));
        var token=await tokens.ObterTokenAsync(deadline.Token);
        using var request=new HttpRequestMessage(HttpMethod.Get,endpoint);
        request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",token);
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        using var response=await http.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,deadline.Token);
        if(response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)tokens.Invalidar(token);
        if(response.StatusCode==HttpStatusCode.NotFound)return null;
        if(response.StatusCode!=HttpStatusCode.OK)
            throw new GuardianHttpException("MM_PROTOCOL_READ_HTTP_"+(int)response.StatusCode);

        const int limite=262144;
        if(response.Content.Headers.ContentLength>limite)throw new GuardianHttpException("MM_PROTOCOL_READ_RESPONSE_TOO_LARGE");
        await using var stream=await response.Content.ReadAsStreamAsync(deadline.Token);
        using var memoria=new MemoryStream();
        var buffer=new byte[8192];int lidos;
        while((lidos=await stream.ReadAsync(buffer,deadline.Token))!=0)
        {
            if(memoria.Length+lidos>limite)throw new GuardianHttpException("MM_PROTOCOL_READ_RESPONSE_TOO_LARGE");
            memoria.Write(buffer,0,lidos);
        }

        try
        {
            using var json=JsonDocument.Parse(memoria.ToArray(),new JsonDocumentOptions{MaxDepth=16});
            var raiz=json.RootElement;
            if(raiz.ValueKind!=JsonValueKind.Object)throw new JsonException();
            var referencia=Texto(raiz,"numeroReferencia",40);
            if(!raiz.TryGetProperty("estadoProtocolo",out var estado)||!estado.TryGetInt32(out var codigoEstado))throw new JsonException();

            // OS DOIS CAMPOS QUE IDENTIFICAM A LINHA. Ausentes, ficam vazios de proposito, e e o
            // caso de uso que recusa - ele compara com o esperado e diz qual divergiu. Inventar
            // um valor aqui, ou cair para "serve para qualquer item", seria o erro: numa varredura
            // real o protocolo 145 casou com dois itens do mesmo pedido justamente por falta do 1009.
            string ambiente="",item="";
            if(raiz.TryGetProperty("camposAdicionais",out var campos)&&campos.ValueKind==JsonValueKind.Array)
                foreach(var campo in campos.EnumerateArray())
                {
                    if(campo.ValueKind!=JsonValueKind.Object)continue;
                    if(!campo.TryGetProperty("numero",out var numero))continue;
                    var n=numero.ValueKind switch
                    {
                        JsonValueKind.Number=>numero.TryGetInt32(out var i)?i:-1,
                        JsonValueKind.String=>int.TryParse(numero.GetString(),NumberStyles.Integer,CultureInfo.InvariantCulture,out var s)?s:-1,
                        _=>-1
                    };
                    if(n<0||!campo.TryGetProperty("valor",out var valor))continue;
                    var texto=valor.ValueKind==JsonValueKind.String?valor.GetString()??"":valor.ToString();
                    if(texto.Length>160)throw new JsonException();
                    if(n==MapeadorProtocoloMm.CampoAmbiente)ambiente=texto;
                    else if(n==MapeadorProtocoloMm.CampoItem)item=texto;
                }
            return new(protocoloId,referencia,ambiente,item,codigoEstado);
        }
        catch(Exception erro) when(erro is JsonException or InvalidOperationException or KeyNotFoundException or FormatException or OverflowException)
        {throw new GuardianHttpException("MM_PROTOCOL_READ_RESPONSE_INVALID");}
    }

    private static string Texto(JsonElement raiz,string nome,int maximo)
    {
        if(!raiz.TryGetProperty(nome,out var valor)||valor.ValueKind!=JsonValueKind.String)throw new JsonException();
        var texto=valor.GetString()??throw new JsonException();
        if(texto.Length>maximo||texto.Any(char.IsControl))throw new JsonException();
        return texto;
    }

    /// <summary>
    /// O cliente HTTP que SO consegue fazer esta leitura. O handler recusa metodo diferente de
    /// GET, host diferente do Guardian e caminho fora de /api/v1/Guardian/ProtocoloPreCadastro/ -
    /// antes de a requisicao sair. Mesmo desenho dos adaptadores de emissor e material.
    /// </summary>
    public sealed class SomenteLeitura:IDisposable
    {
        public HttpClient Client{get;}=new(new HandlerSomenteLeitura(new HttpClientHandler{AllowAutoRedirect=false,UseProxy=false,UseCookies=false})){Timeout=Timeout.InfiniteTimeSpan};
        public void Dispose()=>Client.Dispose();
        private sealed class HandlerSomenteLeitura(HttpMessageHandler inner):DelegatingHandler(inner)
        {
            protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken ct)
            {
                if(request.Method!=HttpMethod.Get
                   ||request.RequestUri is not{Scheme:"https"} uri
                   ||uri.GetLeftPart(UriPartial.Authority)!="https://guardian.cloudprix.com.br"
                   ||!uri.AbsolutePath.StartsWith("/api/v1/Guardian/ProtocoloPreCadastro/",StringComparison.Ordinal))
                    throw new GuardianHttpException("MM_PROTOCOL_READ_REQUEST_REJECTED");
                return base.SendAsync(request,ct);
            }
        }
    }
}
