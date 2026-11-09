using Microsoft.Extensions.Logging;
using System.Globalization;
using System.Net;
using System.Text;
using System.Xml;
using System.Xml.Linq;
using FugaTES.Aplicacao.Contratos.Guardian;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.Guardian;

namespace FugaTES.Integracao.Guardian;

public sealed partial class GuardianContratoSoapClient(HttpClient httpClient, GuardianHttpOptions options)
    : IGuardianContratoSincronizacaoGateway
{
    private readonly ILogger<GuardianContratoSoapClient>? diagnosticLogger;

    public GuardianContratoSoapClient(HttpClient httpClient, GuardianHttpOptions options,
        ILogger<GuardianContratoSoapClient> logger) : this(httpClient, options)
    {
        diagnosticLogger = logger ?? throw new ArgumentNullException(nameof(logger));
    }

    // Os nomes de elemento onde uma mensagem de recusa pode morar. Lista curta e fechada: valor de
    // elemento com nome desconhecido NAO e lido, porque nome conhecido nao prova valor seguro.
    private static readonly string[] MensagemDeRecusa =
        ["Mensagem", "Message", "Descricao", "Detalhe", "Motivo", "ErroDescricao"];

    /// <summary>
    /// Mensagem de recusa em forma segura: sem caractere de controle, espaco normalizado, cortada
    /// em 256. Vazia volta nula - "" num log se le como "o servico nao disse nada", e a diferenca
    /// entre nao dizer e nao haver campo importa aqui.
    /// </summary>
    private static string? Texto(string? valor)
    {
        if (string.IsNullOrWhiteSpace(valor)) return null;
        var limpo = new string(valor.Select(c => char.IsControl(c) ? ' ' : c).ToArray());
        limpo = System.Text.RegularExpressions.Regex.Replace(limpo, @"\s+", " ",
            System.Text.RegularExpressions.RegexOptions.CultureInvariant).Trim();
        return limpo.Length == 0 ? null : limpo[..Math.Min(limpo.Length, 256)];
    }

    private const string GuardianNamespace = "http://toledobrasil.com.br/WS_Guardian";
    private const string Action = GuardianNamespace + "/CadastraContrato";
    private static readonly XNamespace SoapNamespace = "http://schemas.xmlsoap.org/soap/envelope/";
    private static readonly XNamespace ContractNamespace = GuardianNamespace;

    public async Task CadastrarAsync(ContratoGuardianSet26 contrato, CancellationToken cancellationToken)
    {
        _ = await CadastrarComRespostaAsync(contrato, cancellationToken);
    }

    public async Task<ResultadoContratoGuardianComResposta> CadastrarComRespostaAsync(
        ContratoGuardianSet26 contrato, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(contrato);
        if (new[] { contrato.Codigo, contrato.Descricao, contrato.Estado, contrato.TipoLancamento }.Any(string.IsNullOrWhiteSpace))
            throw new GuardianHttpException("Guardian contract request is incomplete.");
        options.ValidateContratoSoapEndpoint();
        var endpoint = options.ContratoSoapEndpoint;
        if (endpoint is null || !endpoint.IsAbsoluteUri || endpoint.Scheme is not ("http" or "https") || options.Timeout <= TimeSpan.Zero)
            throw new GuardianHttpException("Guardian contract SOAP endpoint or timeout is invalid.");

        var envelope = GuardianContratoSoapCodec.CriarCadastro(contrato);
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(options.Timeout);
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
            {
                Content = new StringContent(envelope.ToString(SaveOptions.DisableFormatting), Encoding.UTF8, "text/xml")
            };
            request.Headers.TryAddWithoutValidation("SOAPAction", $"\"{Action}\"");
            using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
            if (!response.IsSuccessStatusCode)
                throw new GuardianHttpException($"Guardian contract request failed with HTTP {(int)response.StatusCode}.");
            await using var stream = await response.Content.ReadAsStreamAsync(timeout.Token);
            using var reader = XmlReader.Create(stream, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            var document = XDocument.Load(reader);
            var body = document.Root?.Name == SoapNamespace + "Envelope"
                ? document.Root.Element(SoapNamespace + "Body") : null;
            var operation = body?.Elements(ContractNamespace + "CadastraContratoResponse").SingleOrDefault();
            var errors = operation?.Descendants().Where(element => element.Name.LocalName == "Erro").ToArray() ?? [];
            if (errors.Length != 1 || !int.TryParse(errors[0].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var code))
                throw new GuardianHttpException("Guardian contract response is not successful.");
            if (code != 0)
            {
                // A RECUSA DO CONTRATO PASSA A TER NOME.
                //
                // Ate 09/11/2026 esta linha lancava so o codigo, e o pipeline o descartava: os
                // contratos 7 e 8 do QAS120 ficaram FALHA_DEFINITIVA com "recusado" e nada mais.
                //
                // O que vai para o log, e por que cada parte e segura:
                //  - o codigo do <Erro>: inteiro, nao e credencial por construcao;
                //  - os NOMES dos elementos da resposta: isso e esquema, nao dado. Eu nao conheco
                //    o envelope de recusa deste servico; os nomes dizem onde a mensagem mora, para
                //    a proxima leitura ser dirigida em vez de adivinhada;
                //  - o que NOS enviamos (codigo, estado, tipo de lancamento, emissor, item): dado
                //    nosso, e sem isso o codigo de recusa nao diz sobre o que ele fala.
                // O corpo cru nao vai, e nenhum valor de elemento desconhecido vai.
                var nomes = operation is null ? "" : string.Join(",", operation.Descendants()
                    .Select(e => e.Name.LocalName).Distinct(StringComparer.Ordinal).Order(StringComparer.Ordinal));
                var mensagem = operation?.Descendants()
                    .Where(e => MensagemDeRecusa.Contains(e.Name.LocalName, StringComparer.OrdinalIgnoreCase))
                    .Select(e => Texto(e.Value)).FirstOrDefault(v => v is not null);
                try
                {
                    diagnosticLogger?.LogWarning(new EventId(16559, "GuardianContractRejected"),
                        "GuardianContractRejected BusinessErrorCode={BusinessErrorCode} ResponseElements={ResponseElements} SafeBusinessMessage={SafeBusinessMessage} RequestContractCode={RequestContractCode} RequestState={RequestState} RequestEntryType={RequestEntryType} RequestEmitterCode={RequestEmitterCode} RequestItemCode={RequestItemCode} RequestHost={RequestHost}",
                        code, nomes, mensagem, contrato.Codigo, contrato.Estado, contrato.TipoLancamento,
                        contrato.CodigoEmissor, contrato.CodigoItem, endpoint.IdnHost);
                }
                catch { /* Diagnostico nao muda o desfecho conhecido nem autoriza reenvio. */ }
                throw new GuardianHttpException("Guardian contract was rejected.")
                { BusinessErrorCode = code, BusinessMessage = mensagem, ResponseElements = nomes };
            }
            var codes = operation?.Descendants().Where(element => element.Name.LocalName == "Contrato")
                .SelectMany(element => element.Elements().Where(child => child.Name.LocalName == "Codigo"))
                .Select(element => element.Value).ToArray() ?? [];
            if (codes.Length > 1 || (codes.Length == 1 && string.IsNullOrWhiteSpace(codes[0])))
                throw new GuardianHttpException("Guardian contract response identity is ambiguous.");
            var sequences=operation?.Descendants().Where(e=>e.Name.LocalName=="Contrato").SelectMany(e=>e.Elements().Where(c=>c.Name.LocalName=="Sequencial")).ToArray() ?? [];
            long? sequence=null;
            if(sequences.Length>1 || (sequences.Length==1 && (!long.TryParse(sequences[0].Value,NumberStyles.Integer,CultureInfo.InvariantCulture,out var parsed) || parsed<=0)))
                throw new GuardianHttpException("Guardian contract sequence is ambiguous.");
            if(sequences.Length==1)sequence=long.Parse(sequences[0].Value,CultureInfo.InvariantCulture);
            return new ResultadoContratoGuardianComResposta(codes.Length == 1 ? codes[0] : null,sequence);
        }
        catch (XmlException exception)
        {
            throw new GuardianHttpException("Guardian contract response is invalid.", exception);
        }
        catch (OperationCanceledException exception) when (!cancellationToken.IsCancellationRequested)
        {
            throw new GuardianHttpException("Guardian contract request timed out.", exception);
        }
    }
}
