using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Globalization;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Contratos.Recebimento;
using FugaTES.Aplicacao.Modelos.Guardian;

namespace FugaTES.Integracao.Guardian;

public sealed partial class GuardianSet26HttpClient(HttpClient httpClient, GuardianHttpOptions options, GuardianTokenClient tokenClient)
    : IPreCadastroGuardianSet26Gateway, IEmissorGuardianSet26Gateway, ITransportadoraGuardianSet26Gateway, IItemGuardianSet26Gateway
{
    private const string EmissorEndpoint = "/api/v0/Guardian/Emissor";
    private const string ItemEndpoint = "/api/v0/Guardian/Item";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public async Task EnviarAsync(EmissorGuardianSet26 emissor, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(emissor);
        ValidateEmissor(emissor);
        using var response = await SendAsync(options.ResolveEndpoint(EmissorEndpoint, nameof(EmissorEndpoint)), emissor, cancellationToken);
    }

    public async Task EnviarAsync(TransportadoraGuardianSet26 transportadora, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(transportadora);
        ValidateText(transportadora.Codigo, 20, false, "codigo");
        ValidateText(transportadora.Descricao, 50, true, "descricao");
        ValidateText(transportadora.RazaoSocial, 50, true, "razaoSocial");
        using var response = await SendAsync(options.ResolveEndpoint(options.TransportadoraEndpoint, nameof(options.TransportadoraEndpoint)), transportadora, cancellationToken);
    }

    // Guardian Item: POST /api/v0/Guardian/Item. Valida apenas a PRESENCA do minimum wire comprovado
    // (codigo, tipo, nome); estado e opcional. Nenhuma regra de negocio sobre o VALOR de tipo ou
    // fatorConversao e aplicada aqui: ambos seguem verbatim para o wire.
    public async Task EnviarAsync(ItemGuardianSet26 item, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(item);
        if (string.IsNullOrWhiteSpace(item.Codigo) || string.IsNullOrWhiteSpace(item.Tipo) || string.IsNullOrWhiteSpace(item.Nome))
            throw new GuardianHttpException("Guardian item request is incomplete.");
        using var response = await SendAsync(options.ResolveEndpoint(ItemEndpoint, nameof(ItemEndpoint)), item, cancellationToken);
    }

    public async Task<ProtocoloGuardianSet26> EnviarAsync(PreCadastroRecebimentoGuardianSet26 preCadastro, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(preCadastro);
        if (preCadastro.NumeroReferencia is { Length: > 10 })
            throw new GuardianHttpException("Guardian pre-registration reference exceeds ten characters.");
        if (preCadastro.Id != 0 || preCadastro.CodigoFluxo != "FLX_RECEBIMENTO" ||
            new[] { preCadastro.CodigoItem, preCadastro.CodigoEmissor,
                preCadastro.CodigoContrato, preCadastro.NumeroReferencia, preCadastro.UrlParaRetorno }.Any(string.IsNullOrWhiteSpace) ||
            preCadastro.IdAgenda <= 0 || preCadastro.CamposAdicionais is null)
            throw new GuardianHttpException("Guardian pre-registration request is invalid.");
        ValidatePreCadastroText(preCadastro.CodigoFluxo, 50, false, "codigoFluxo");
        ValidatePreCadastroText(preCadastro.CodigoItem, 30, false, "codigoItem");
        ValidatePreCadastroText(preCadastro.CodigoEmissor, 20, false, "codigoEmissor");
        // The approved ACM reception flow may leave the carrier to the Guardian agent.
        // Null is omitted by the DTO. A supplied carrier is still validated verbatim.
        ValidatePreCadastroText(preCadastro.CodigoTransportadora, 20, true, "codigoTransportadora");
        ValidatePreCadastroText(preCadastro.CodigoContrato, 20, false, "codigoContrato");
        // 20, nao 10: a referencia de ACM virou "ACM-" + contrato sem zeros + "-D"/"-C" em
        // 08/11/2026, e com 10 digitos de contrato ela da 16. Este e o guarda de fio - o limite
        // real do Guardian para o campo nao esta documentado; o que se sabe e que ele aceitou
        // "ACM-6-D". O formato em si e decidido em MapeadorContratoAcmGuardian.
        ValidatePreCadastroText(preCadastro.NumeroReferencia, 20, false, "numeroReferencia");
        ValidatePreCadastroText(preCadastro.UrlParaRetorno, int.MaxValue, false, "urlParaRetorno");
        if (!Uri.TryCreate(preCadastro.UrlParaRetorno, UriKind.Absolute, out var callback) ||
            callback.Scheme is not ("http" or "https"))
            throw new GuardianHttpException("Guardian pre-registration callback is invalid.");
        ValidatePreCadastroText(preCadastro.PlacaVeiculo, 20, true, "placaVeiculo");
        ValidatePreCadastroText(preCadastro.PlacaCarreta, 20, true, "placaCarreta");
        ValidatePreCadastroText(preCadastro.Identificador, 24, true, "identificador");
        ValidatePreCadastroText(preCadastro.CodigoMotorista, 20, true, "codigoMotorista");
        ValidatePreCadastroText(preCadastro.CodigoVeiculo, 20, true, "codigoVeiculo");
        ValidatePreCadastroText(preCadastro.CodigoTipoVeiculo, 20, true, "codigoTipoVeiculo");
        var numbers = new HashSet<int>();
        foreach (var field in preCadastro.CamposAdicionais)
        {
            if (field is null || !numbers.Add(field.Numero))
                throw new GuardianHttpException("Guardian pre-registration additional fields are ambiguous.");
            ValidatePreCadastroText(field.Valor, 50, false, "camposAdicionais.valor");
        }
        // Dois conjuntos nomeados: o que o Guardian aceita hoje (1000 sentido, 1001 centro,
        // 1003 "0", 1006 ambiente) e o historico de 25/10, que outro fluxo ainda monta. Qualquer
        // outra combinacao continua recusada. Ver CamposAdicionaisAcm.
        var atuais = FugaTES.Aplicacao.Configuracao.CamposAdicionaisAcm.Atuais(numbers);
        if (!atuais && !FugaTES.Aplicacao.Configuracao.CamposAdicionaisAcm.Historicos(numbers))
            throw new GuardianHttpException("Guardian pre-registration additional fields are incomplete.");
        if (preCadastro.TransportadoraPreenchidaNoGuardian)
        {
            // O TIPO POR LISTA, A OPERACAO POR FORMA.
            //
            // Esta guarda exigia campo 1000 == "AC3P" e campo 1003 == "10". As duas coisas
            // estavam erradas, e os contratos 7 e 8 do QAS120 mostraram as duas em 09/11/2026:
            //
            //  - sao de VENDA (AC3S), aprovada pelo R170; com a igualdade em "AC3P" nenhum
            //    contrato de venda chegava ao Guardian;
            //  - vieram com operacao 40 e 50 - DUAS operacoes para o mesmo sentido de negocio.
            //    E exatamente o que o texto do R170 diz ("10 e 30 sao ambos compra"), e por isso
            //    nenhum valor fixo serve aqui: cravar "40" repetiria o erro com outro numero.
            //
            // O par fechado (tipo + pesagem) nao pode ser conferido neste ponto, porque o tipo de
            // pesagem nao vai no payload do pre-cadastro. Ele e exigido antes, no escopo e no
            // AcmR57Mapping. O que sobra aqui e: tipo na lista aprovada, centro permitido, e
            // operacao com FORMA de codigo de operacao do SAP - presente e numerica, nao um
            // rotulo nem um marcador.
            var centro = atuais ? 1001 : 1002;
            var contexto = preCadastro.CodigoTransportadora is null &&
                preCadastro.CamposAdicionais.Any(c => c.Numero == centro &&
                    FugaTES.Aplicacao.Configuracao.CentrosAcm.EhPermitido(c.Valor)) &&
                // No conjunto ATUAL o 1003 nao carrega informacao: vai "0", por decisao do
                // operador em 09/11/2026, e e assim que o Guardian aceitou (protocolo 98). Pinar
                // o valor aqui nao repete o erro do "10": la o campo era a operacao do SAP, que
                // varia (40 e 50 sao ambos venda); aqui ele e um lugar vazio, e um numero de
                // operacao aparecendo nele e sinal de payload montado pela regra velha.
                // No HISTORICO ele e a operacao, e ai so a forma pode ser conferida.
                preCadastro.CamposAdicionais.Any(c => c.Numero == 1003 && (atuais
                    ? c.Valor == FugaTES.Aplicacao.Configuracao.CamposAdicionaisAcm.ValorCampo1003
                    : c.Valor is { Length: >= 1 and <= 4 } && c.Valor.All(char.IsAsciiDigit))) &&
                // No conjunto atual o 1000 e o SENTIDO da pesagem; no historico e o tipo de
                // contrato. Conferir o significado errado aqui recusaria payload bom.
                preCadastro.CamposAdicionais.Any(c => c.Numero == 1000 && (atuais
                    ? c.Valor is "E" or "S"
                    : FugaTES.Aplicacao.Configuracao.AcmInboundWindowOptions.TipoContratoAprovado(c.Valor))) &&
                (!atuais || preCadastro.CamposAdicionais.Any(c =>
                    c.Numero == FugaTES.Aplicacao.Configuracao.CampoAmbienteGuardian.Numero &&
                    !string.IsNullOrWhiteSpace(c.Valor)));
            if (!contexto)
                throw new GuardianHttpException("Guardian carrier completion context is not approved.");
        }
        else if (preCadastro.CodigoTransportadora is null)
            throw new GuardianHttpException("Guardian carrier completion decision is required.");
        if (preCadastro.Documentos is null)
            throw new GuardianHttpException("Guardian pre-registration documents are invalid.");
        foreach (var document in preCadastro.Documentos)
        {
            if (document is null || document.Count != 2 ||
                document.Keys.Any(key => key is not ("descricao" or "pesoOrigem")) ||
                !document.TryGetValue("descricao", out var description) ||
                !document.TryGetValue("pesoOrigem", out var originWeight))
                throw new GuardianHttpException("Guardian pre-registration document schema is invalid.");
            ValidatePreCadastroText(description, 40, false, "documentos.descricao");
            ValidatePreCadastroText(originWeight, 13, false, "documentos.pesoOrigem");
        }
        var endpoint = options.ResolveEndpoint(options.PreCadastroEndpoint, nameof(options.PreCadastroEndpoint));
        var payload = new GuardianPreCadastroRequestDto(
            new GuardianPreCadastroConfiguracaoDto(preCadastro.UrlParaRetorno), preCadastro);
        using var response = await SendAsync(endpoint, payload, cancellationToken);
        try
        {
            using var document = JsonDocument.Parse(await response.Content.ReadAsStreamAsync(cancellationToken));
            if (!document.RootElement.TryGetProperty("id", out var protocolElement) ||
                protocolElement.ValueKind != JsonValueKind.Number ||
                !document.RootElement.TryGetProperty("dataCadastro", out var createdElement) ||
                createdElement.ValueKind != JsonValueKind.String ||
                !Regex.IsMatch(createdElement.GetString()!, @"(?:Z|[+-]\d{2}:\d{2})$", RegexOptions.CultureInvariant))
                throw new GuardianHttpException("Guardian pre-registration response is invalid.");
            var dto = document.RootElement.Deserialize<GuardianPreCadastroResponseDto>(JsonOptions);
            if (dto is null || dto.Id <= 0 || dto.DataCadastro is null)
                throw new GuardianHttpException("Guardian pre-registration response is invalid.");
            if (document.RootElement.TryGetProperty("numeroTicket", out var ticketElement))
            {
                if (ticketElement.ValueKind != JsonValueKind.Null &&
                    (ticketElement.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(ticketElement.GetString())))
                    throw new GuardianHttpException("Guardian pre-registration ticket is invalid.");
            }
            return new ProtocoloGuardianSet26(dto.Id.ToString(CultureInfo.InvariantCulture), dto.DataCadastro, dto.NumeroTicket);
        }
        catch (JsonException exception)
        {
            throw new GuardianHttpException("Guardian pre-registration response is invalid.", exception);
        }
    }

    private static void ValidatePreCadastroText(string? value, int maximumLength, bool optional, string field)
    {
        if (optional && value is null) return;
        var marker = value?.Trim();
        if (string.IsNullOrWhiteSpace(value) || value.Length > maximumLength ||
            string.Equals(marker, "NÃO VALIDADO", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(marker, "NAO VALIDADO", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(marker, "PENDENTE", StringComparison.OrdinalIgnoreCase) ||
            (marker!.StartsWith('[') && marker.EndsWith(']')))
            throw new GuardianHttpException($"Guardian pre-registration field {field} is invalid or unverified.");
    }

    private async Task<HttpResponseMessage> SendAsync(Uri endpoint, object payload, CancellationToken cancellationToken)
    {
        var token = await tokenClient.ObterTokenAsync(cancellationToken);
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(options.Timeout);
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
            {
                Content = JsonContent.Create(payload, options: JsonOptions)
            };
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseContentRead, timeout.Token);
            if (response.IsSuccessStatusCode)
                return response;
            if (response.StatusCode is System.Net.HttpStatusCode.Unauthorized or System.Net.HttpStatusCode.Forbidden)
                tokenClient.Invalidar(token);
            response.Dispose();
            throw new GuardianHttpException($"Guardian operation failed with HTTP {(int)response.StatusCode}.");
        }
        catch (OperationCanceledException exception) when (!cancellationToken.IsCancellationRequested)
        {
            throw new GuardianHttpException("Guardian operation timed out.", exception);
        }
    }

    private static void ValidateEmissor(EmissorGuardianSet26 emissor)
    {
        ValidateText(emissor.Codigo, 20, false, "codigo");
        ValidateText(emissor.Descricao, 50, true, "descricao");
        ValidateText(emissor.RazaoSocial, 50, true, "razaoSocial");
        if (emissor.Estado is not ("0" or "1") || emissor.TipoDocumento is not ("0" or "1"))
            throw new GuardianHttpException("Guardian emissor state or document type is invalid.");
    }

    private static void ValidateText(string? value, int maxLength, bool required, string field)
    {
        if ((required && string.IsNullOrWhiteSpace(value)) || value?.Length > maxLength)
            throw new GuardianHttpException($"Guardian field {field} is invalid.");
    }
}
