using System.Text.Json;
using FugaTES.Aplicacao.CasosDeUso.Recebimento;
using FugaTES.Aplicacao.Modelos.Recebimento;

namespace FugaTES.Callback.Http;

public static partial class GuardianCallbackEndpoint
{
    public const string Route = "/api/guardian/set26/callback/recebimento";

    public static void Map(IEndpointRouteBuilder endpoints)
        => Map(endpoints, Route);

    public static void Map(IEndpointRouteBuilder endpoints, string route)
    {
        ArgumentNullException.ThrowIfNull(endpoints);
        if (string.IsNullOrWhiteSpace(route)) throw new ArgumentException("Callback route is required.", nameof(route));
        endpoints.MapPost(route, (HttpContext context) => HandleAsync(context));
    }

    public static void MapEvento(IEndpointRouteBuilder endpoints, string route)
    {
        ArgumentNullException.ThrowIfNull(endpoints);
        if (string.IsNullOrWhiteSpace(route)) throw new ArgumentException("Callback route is required.", nameof(route));
        endpoints.MapPost(route, (HttpContext context) => HandleEventoAsync(context));
    }

    private static async Task HandleEventoLegacyAsync(HttpContext context)
    {
        ArgumentNullException.ThrowIfNull(context);
        if (!context.Request.HasJsonContentType())
        {
            await WriteErrorAsync(context, StatusCodes.Status415UnsupportedMediaType, "INVALID_CONTENT_TYPE");
            return;
        }
        try
        {
            var dto = await context.Request.ReadFromJsonAsync<GuardianEventoHttpDto>(context.RequestAborted)
                ?? throw new ArgumentException("Callback body is required.");
            await context.RequestServices.GetRequiredService<ProcessarEventoGuardianCasoDeUso>()
                .ExecutarAsync(dto.Mapear(), context.RequestAborted);
            context.Response.StatusCode = StatusCodes.Status200OK;
            context.Response.ContentType = "text/plain";
            await context.Response.WriteAsync("OK", context.RequestAborted);
        }
        catch (JsonException)
        {
            await WriteErrorAsync(context, StatusCodes.Status400BadRequest, "INVALID_JSON");
        }
        catch (ArgumentException)
        {
            await WriteErrorAsync(context, StatusCodes.Status400BadRequest, "INVALID_CALLBACK");
        }
        catch (InvalidOperationException)
        {
            await WriteErrorAsync(context, StatusCodes.Status409Conflict, "CALLBACK_CONFLICT");
        }
        catch (OperationCanceledException) when (context.RequestAborted.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            await WriteErrorAsync(context, StatusCodes.Status500InternalServerError, "CALLBACK_FAILED");
        }
    }

    private static async Task HandleLegacyAsync(HttpContext context)
    {
        ArgumentNullException.ThrowIfNull(context);
        try
        {
            var dto = await context.Request.ReadFromJsonAsync<GuardianCallbackHttpDto>(context.RequestAborted)
                ?? throw new ArgumentException("Callback body is required.");
            var useCase = context.RequestServices.GetRequiredService<ProcessarCallbackGuardianMvpCasoDeUso>();
            var result = await useCase.ExecutarAsync(dto.Mapear(), context.RequestAborted);
            var status = result.Status == StatusCallbackGuardianMvp.Aceito ? "ACEITO" : "IDEMPOTENTE";
            context.Response.StatusCode = StatusCodes.Status200OK;
            await context.Response.WriteAsJsonAsync(new { status }, context.RequestAborted);
        }
        catch (JsonException)
        {
            await WriteErrorAsync(context, StatusCodes.Status400BadRequest, "INVALID_JSON");
        }
        catch (ArgumentException)
        {
            await WriteErrorAsync(context, StatusCodes.Status400BadRequest, "INVALID_CALLBACK");
        }
        catch (InvalidOperationException)
        {
            await WriteErrorAsync(context, StatusCodes.Status409Conflict, "CALLBACK_CONFLICT");
        }
    }

    /// <summary>
    /// TODA RECUSA DEIXA LINHA NO JOURNAL, e nao so corpo na resposta.
    ///
    /// Em 07/11/2026 a pesagem do QAS120 levou 400 pelo Guardian e passou por curl com o MESMO
    /// payload. A resposta nomeia a causa - e o Guardian nao mostra o corpo. Do nosso lado o
    /// sintoma era um 400 sem nenhuma pista, e eu queimei tres hipoteses erradas antes de
    /// perceber que a informacao existia e estava sendo jogada fora na borda.
    ///
    /// E o mesmo padrao da reserva do SD na mesma manha: a causa estava na mao e nao era dita.
    /// </summary>
    private static async Task WriteErrorAsync(HttpContext context, int statusCode, string error, string? campo = null)
    {
        // Nivel pelo que o codigo SIGNIFICA: 4xx e recusa nossa e precisa aparecer; 5xx e falha.
        // Nada do corpo recebido entra no log - so o codigo, o campo e a origem.
        context.RequestServices.GetService<ILoggerFactory>()
            ?.CreateLogger(typeof(GuardianCallbackEndpoint))
            .Log(statusCode >= 500 ? LogLevel.Error : LogLevel.Warning,
                "CALLBACK_RECUSADO: {Status} {Erro}{Campo} — origem {Origem}, rota {Rota}, {Bytes} byte(s).",
                statusCode, error, campo is null ? "" : $" (campo {campo})",
                context.Connection.RemoteIpAddress?.ToString() ?? "(sem origem)",
                context.Request.Path.Value ?? "(sem rota)",
                context.Request.ContentLength?.ToString() ?? "?");

        context.Response.StatusCode = statusCode;
        // Dois ramos e nao um ternario: sao tipos anonimos diferentes, e o corpo sem "field"
        // precisa continuar identico ao de antes - ha quem leia essa resposta.
        if (campo is null)
            await context.Response.WriteAsJsonAsync(new { error }, CancellationToken.None);
        else
            await context.Response.WriteAsJsonAsync(new { error, field = campo }, CancellationToken.None);
    }
}
