using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.Json;
using FugaTES.Aplicacao.Servicos.ManualRetry;

namespace FugaTES.Integracao.Guardian;

public sealed partial class GuardianSet26HttpClient
{
    // Same token provider/adapter as automatic ACM. This method can only read one known ID.
    public async Task<AcmGuardianProtocolObservation?> ConsultarProtocoloAcmAsync(long id,int signatureId,CancellationToken ct)
    {
        if(id<=0||signatureId<=0||options.BaseUrl?.AbsoluteUri!="https://guardian.cloudprix.com.br/")
            throw new GuardianHttpException("ACM_PROTOCOL_READ_PROFILE_INVALID");
        var endpoint=options.ResolveEndpoint("/api/v1/Guardian/ProtocoloPreCadastro/"+id.ToString(CultureInfo.InvariantCulture)+
            "?idAssinatura="+signatureId.ToString(CultureInfo.InvariantCulture),"ProtocolRead");
        var token=await tokenClient.ObterTokenAsync(ct);
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(ct);deadline.CancelAfter(options.Timeout);
        using var request=new HttpRequestMessage(HttpMethod.Get,endpoint);
        request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",token);
        request.Headers.Accept.Add(new("application/json"));
        using var response=await httpClient.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,deadline.Token);
        if(response.StatusCode==HttpStatusCode.NotFound)return null;
        if(response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)tokenClient.Invalidar(token);
        if(response.StatusCode!=HttpStatusCode.OK)throw new GuardianHttpException("ACM_PROTOCOL_READ_HTTP_"+(int)response.StatusCode);
        var body=await ReadBoundedR57Async(response.Content,65536,deadline.Token);
        try
        {
            if(body is null)throw new JsonException();
            using var document=JsonDocument.Parse(body);var root=document.RootElement;
            static void Unique(JsonElement e)
            {
                if(e.ValueKind!=JsonValueKind.Object||e.EnumerateObject().GroupBy(p=>p.Name,StringComparer.OrdinalIgnoreCase).Any(g=>g.Count()!=1))
                    throw new JsonException();
            }
            static string Text(JsonElement e,string name,int max)
            {
                var v=e.GetProperty(name);var t=v.ValueKind==JsonValueKind.String?v.GetString():null;
                if(string.IsNullOrWhiteSpace(t)||t.Length>max||t.Any(char.IsControl))throw new JsonException();return t;
            }
            Unique(root);
            if(root.GetProperty("id").GetInt64()!=id)throw new JsonException();
            if(root.TryGetProperty("idAssinatura",out var scope)&&scope.GetInt32()!=signatureId)throw new JsonException();
            var extras=new Dictionary<int,string>();
            var fields=root.GetProperty("camposAdicionais");
            if(fields.ValueKind!=JsonValueKind.Array||fields.GetArrayLength()>32)throw new JsonException();
            foreach(var f in fields.EnumerateArray())
            {
                Unique(f);var number=f.GetProperty("numero").GetInt32();
                // Retain only classified integration metadata, never arbitrary additional values.
                if(number is 1000 or 1001 or 1003 or 1006)
                    if(!extras.TryAdd(number,Text(f,"valor",20)))throw new JsonException();
            }
            string? callback=null;
            if(root.TryGetProperty("urlRetorno",out var url)&&url.ValueKind!=JsonValueKind.Null)
            {
                var text=Text(root,"urlRetorno",2048);
                if(!Uri.TryCreate(text,UriKind.Absolute,out var parsed)||parsed.Scheme is not("http" or "https")||parsed.UserInfo.Length!=0)
                    throw new JsonException();
                // Only the origin is needed for the callback warning. Do not retain URL tokens.
                callback=parsed.GetLeftPart(UriPartial.Authority);
            }
            return new(id,Text(root,"codigoContrato",20),Text(root,"codigoItem",30),Text(root,"codigoEmissor",20),
                Text(root,"numeroReferencia",40),root.GetProperty("estadoProtocolo").GetInt32(),extras,callback,
                Convert.ToHexString(SHA256.HashData(body)));
        }
        catch(Exception e) when(e is JsonException or InvalidOperationException or KeyNotFoundException or FormatException or OverflowException)
        {throw new GuardianHttpException("ACM_PROTOCOL_READ_RESPONSE_INVALID");}
    }
}
