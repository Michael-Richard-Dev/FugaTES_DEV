using System.Security.Claims;
using FugaTES.Aplicacao.Servicos.Mm;
namespace FugaTES.Callback.Http;

/// <summary>
/// Conciliacao de uma linha de MM: gravar o protocolo que JA EXISTE no Guardian.
///
/// A ROTA E IRMA DA DE REENVIO, e isso foi decisao do operador em 01/12/2026: a conciliacao fica
/// junto do reenvio, no mesmo servico de comandos e sob a mesma politica. A consequencia, dita na
/// hora da decisao: enquanto o retry-policy.json de um ambiente tiver "enabled": false, o
/// MmRetryCommandComposition nao se compoe, e esta rota NAO EXISTE naquele ambiente - nem para
/// conciliar. Nos tres QAS, em 30/11/2026, o enabled esta false de proposito, porque true exige
/// os atestados do operador (OperatorSid e AuthorizationReference).
///
/// GET confere e nao grava; POST grava. Os dois correm o MESMO caminho de decisao - o unico efeito
/// do POST e o UPDATE no fim -, entao nao existe previa que aprove o que a gravacao recusa.
///
/// O id do protocolo vem na QUERY, e nao no corpo. Ele nao e derivavel: o Guardian le protocolo
/// por id e nao por referencia, entao alguem - uma varredura ou o operador - tem de informa-lo. E
/// por isso que as quatro conferencias existem no caso de uso: um id digitado errado e o cenario
/// esperado, nao o excepcional.
/// </summary>
public static class MmConciliacaoEndpoint
{
    public const string Route=MmRetryEndpoint.Route+"/guardian";

    public static void MapCandidate(IEndpointRouteBuilder app)
    {
        app.MapGet(Route,Conferir).RequireAuthorization(AcmManualRetryEndpoint.Policy);
        app.MapPost(Route,Gravar).RequireAuthorization(AcmManualRetryEndpoint.Policy);
    }

    private static (bool Autenticado,string Sid) Operador(HttpContext c)
    {
        var sids=c.User.FindAll(ClaimTypes.PrimarySid).Select(x=>x.Value).Distinct().ToArray();
        return (c.User.Identity?.IsAuthenticated==true&&sids.Length==1,sids.Length==1?sids[0]:"");
    }

    private static async Task<IResult> Conferir(HttpContext c,string pedido,string item,long protocoloId,ConciliacaoProtocoloMm caso)
        =>await Executar(c,pedido,item,protocoloId,caso,gravar:false);

    private static async Task<IResult> Gravar(HttpContext c,string pedido,string item,long protocoloId,ConciliacaoProtocoloMm caso)
        =>await Executar(c,pedido,item,protocoloId,caso,gravar:true);

    private static async Task<IResult> Executar(HttpContext c,string pedido,string item,long protocoloId,ConciliacaoProtocoloMm caso,bool gravar)
    {
        c.Response.Headers.CacheControl="no-store";
        var (autenticado,sid)=Operador(c);
        if(!autenticado)return Results.StatusCode(403);
        try
        {
            var r=gravar
                ?await caso.ConciliarAsync(pedido,item,protocoloId,c.RequestAborted,sid)
                :await caso.ConferirAsync(pedido,item,protocoloId,c.RequestAborted,sid);
            // RECUSA NAO E ERRO DE SERVIDOR. Toda recusa do caso de uso ja vem com codigo e motivo
            // legivel - 409 diz "o estado nao permite", que e exatamente o caso, e a tela mostra o
            // motivo em vez de um "indisponivel" generico.
            return Results.Json(new{code=r.Codigo,message=r.Mensagem,reconciled=r.Conciliado,protocolId=protocoloId},
                statusCode:r.Conciliado?200:409);
        }
        catch(OperationCanceledException) when(c.RequestAborted.IsCancellationRequested){throw;}
        catch(Exception erro)
        {
            // A CAUSA VAI PARA O JOURNAL, e so o codigo para o cliente.
            //
            // Nao e a mesma coisa que o catch que custou o dia 30/11/2026: aquele trocava a causa
            // por um rotulo e NAO a escrevia em lugar nenhum - um 42501 ficou invisivel por
            // semanas em tres ambientes. Aqui o cliente recebe um codigo porque detalhe interno
            // nao vai para fora, e a causa fica no stderr do servico, onde se procura.
            Console.Error.WriteLine($"MM_CONCILIACAO_FALHA: {erro.GetType().Name}: {erro.Message}"
                +(erro.InnerException is {} inner?$" <- {inner.GetType().Name}: {inner.Message}":""));
            return Results.Json(new{code="MM_CONCILIACAO_INDISPONIVEL"},statusCode:503);
        }
    }
}
