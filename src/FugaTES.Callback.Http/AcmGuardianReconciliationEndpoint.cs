using System.Security.Claims;
using System.Text.Json;
using FugaTES.Aplicacao.Servicos.ManualRetry;
namespace FugaTES.Callback.Http;
public static class AcmGuardianReconciliationEndpoint
{
    public const string Route=AcmManualRetryEndpoint.Route+"/guardian";
    static AcmRetryActor Actor(HttpContext c)
    {
        var sids=c.User.FindAll(ClaimTypes.PrimarySid).Select(c=>c.Value).Distinct().ToArray();
        return new(c.User.Identity?.IsAuthenticated==true&&sids.Length==1,sids.Length==1?sids[0]:"");
    }
    public static void Map(IEndpointRouteBuilder endpoints)
    {
        endpoints.MapGet(Route,async(HttpContext c,Guid integrationId,long? protocolId,AcmGuardianReconciliationService s)=>
        {
            c.Response.Headers.CacheControl="no-store";
            return Results.Json(await s.PreviewAsync(integrationId,protocolId,Actor(c),c.RequestAborted));
        }).RequireAuthorization(AcmManualRetryEndpoint.Policy);
        endpoints.MapPost(Route,async(HttpContext c,Guid integrationId,AcmGuardianReconciliationService s)=>
        {
            c.Response.Headers.CacheControl="no-store";
            if(!c.Request.HasJsonContentType())return Results.StatusCode(415);
            var bytes=new byte[2049];var size=0;
            while(size<bytes.Length){var n=await c.Request.Body.ReadAsync(bytes.AsMemory(size),c.RequestAborted);if(n==0)break;size+=n;}
            if(size>2048)return Results.StatusCode(413);
            try
            {
                var r=JsonSerializer.Deserialize<AcmGuardianReconciliationRequest>(bytes.AsSpan(0,size),
                    new JsonSerializerOptions(JsonSerializerDefaults.Web){UnmappedMemberHandling=System.Text.Json.Serialization.JsonUnmappedMemberHandling.Disallow});
                if(r is null||r.IntegrationId!=integrationId)return Results.BadRequest();
                var result=await s.ApplyAsync(r,Actor(c),c.RequestAborted);
                return Results.Json(result,statusCode:result.Applied?200:409);
            }
            catch(JsonException){return Results.BadRequest();}
        }).RequireAuthorization(AcmManualRetryEndpoint.Policy);
    }
}
