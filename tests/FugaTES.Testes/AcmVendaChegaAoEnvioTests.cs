using System.Net;
using System.Text;
using System.Text.Json;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Contratos.Recebimento;
using FugaTES.Aplicacao.Modelos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Servicos.ContratosSapToledo;
using FugaTES.Aplicacao.Servicos.Mvp;
using FugaTES.Integracao.Guardian;

namespace FugaTES.Testes;

/// <summary>
/// CONTRATO DE VENDA CHEGA AO ENVIO.
///
/// O R170 aprovou venda em tres lugares - EscopoContratoAprovado (AC3S+S), o escopo SQL do motor
/// e o TipoLancamento 309838 do mapeador - e o caminho de ENVIO continuava exigindo "AC3P" em
/// dois pontos. Em 09/11/2026 os contratos 7 e 8 do QAS120 ("ACM contrato venda a terceiros",
/// centro 3011, AC3S/S) passaram pelos tres e pararam nesses dois: venda aprovada e meia.
///
/// Os mesmos contratos derrubaram a segunda igualdade. Vieram com operacao 40 e 50 - DUAS
/// operacoes para o mesmo sentido de negocio, exatamente o que o texto do R170 afirma ("10 e 30
/// sao ambos compra"). Nenhum valor fixo serve no campo 1003: cravar "40" repetiria o defeito com
/// outro numero. O que se confere ali e FORMA.
/// </summary>
public sealed class AcmVendaChegaAoEnvioTests
{
    private const string Venda = "AC3S";
    private const string Compra = "AC3P";
    private const string Callback = "https://callback.invalid/approved";

    private static ContratoSapToledoSnapshot Contrato(string? tipo, string? pesagem, string operacao,
        string numero = "0000000007") =>
        new(null, numero, tipo, "ACM contrato venda a terceiros", null, null, null, null, null, "T",
            150000.000m, null, "0020000104", "000000000007000002", pesagem,
            null, null, null, null, 99m, "3011", operacao, []) { Item = "000020", UnidCont = "KG" };

    private static (VersaoContratoSapToledo Versao, AcmR57Vinculos Vinculos) Entrada(
        ContratoSapToledoSnapshot s, string referencia)
    {
        var canonico = new ContratoSapToledoCanonicalizer().Canonicalizar(s);
        var id = Guid.NewGuid();
        var versao = new VersaoContratoSapToledo(ResultadoRegistroVersaoContrato.Criada, s.NumeroContrato, 1,
            canonico.FingerprintSha256, id, canonico.Snapshot);
        var vinculos = new AcmR57Vinculos(s.NumeroContrato, s.Item, s.Centro!, canonico.FingerprintSha256,
            s.NumeroContrato.TrimStart('0'), "308102", s.TipoContrato == Venda ? "309838" : "309837",
            s.IdParceiro!, s.Material!, s.IdParceiro!.TrimStart('0'), s.Material!.TrimStart('0'),
            "", 0m, referencia, "SYNTHETIC-ADDITIONAL-PROOF", Callback,
            "SYNTHETIC-MAPPING-PROOF", "", "", "SYNTHETIC-ADDITIONAL-PROOF", true)
        {
            RestBinding = new(id, 1, s.NumeroContrato, canonico.FingerprintSha256, "SYNTH-CARRIER",
                "FLX_RECEBIMENTO", "SYNTHETIC-CARRIER-PROOF", "SYNTHETIC-FLOW-PROOF"),
            CallbackBinding = new("HML", Callback, "192.0.2.1/32", true, true, "SYNTHETIC-CALLBACK-PROOF"),
            Ambiente = "DEV110"
        };
        return (versao, vinculos);
    }

    /// <summary>
    /// O caso dos contratos 7 e 8, com as duas operacoes que o SAP mandou de verdade. A referencia
    /// sai com "C" de carga - o outro lado da regra que o operador fechou em 08/11/2026 - e ela
    /// vem do mapeador, nao de um literal, para o teste continuar valendo se o formato mudar.
    /// </summary>
    [Theory]
    [InlineData("40", "0000000007", "ACM-7-C")]
    [InlineData("50", "0000000008", "ACM-8-C")]
    public void Venda_chega_ao_plano_de_envio_com_qualquer_operacao(string operacao, string numero, string referencia)
    {
        var contrato = Contrato(Venda, "S", operacao, numero);
        Assert.Equal(referencia, MapeadorContratoAcmGuardian.MapearCamposConfirmados(contrato).NumeroReferencia);
        var (versao, vinculos) = Entrada(contrato, referencia);

        var plano = AcmR57Mapping.Criar(versao, vinculos);

        Assert.Equal(referencia, plano.Protocolo.Dados.NumeroReferencia);
        // A numeracao do Guardian de hoje: o 1000 leva o SENTIDO ("S" para venda), nao o tipo de
        // contrato, e a operacao do SAP nao vai em campo nenhum.
        Assert.Equal("S", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1000).Valor);
        Assert.Equal("3011", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1001).Valor);
        Assert.Equal("0", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1003).Valor);
        Assert.Equal("DEV110", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1006).Valor);
        Assert.DoesNotContain(1002, plano.Protocolo.Dados.CamposAdicionais.Select(c => c.Numero));
        Assert.Equal("309838", plano.Contrato.TipoLancamento);
    }

    /// <summary>
    /// Compra continua passando, com as operacoes dela. Abrir para venda nao podia fechar o lado
    /// que ja funcionava.
    /// </summary>
    [Theory]
    [InlineData("10")]
    [InlineData("30")]
    public void Compra_continua_chegando_ao_plano_de_envio(string operacao)
    {
        var contrato = Contrato(Compra, "E", operacao);
        var (versao, vinculos) = Entrada(contrato, "ACM-7-D");

        var plano = AcmR57Mapping.Criar(versao, vinculos);

        Assert.Equal("ACM-7-D", plano.Protocolo.Dados.NumeroReferencia);
        Assert.Equal("E", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1000).Valor);
        Assert.Equal("0", plano.Protocolo.Dados.CamposAdicionais.Single(c => c.Numero == 1003).Valor);
        Assert.Equal("309837", plano.Contrato.TipoLancamento);
    }

    /// <summary>
    /// O PAR CONTINUA FECHADO, e esta linha tambem APERTOU: antes bastava o tipo, e snapshot sem
    /// tipo de pesagem passava daqui para morrer mais adiante, sem nomear a causa.
    /// </summary>
    [Theory]
    [InlineData(Compra, "S")]
    [InlineData(Venda, "E")]
    [InlineData(Venda, null)]
    [InlineData(Compra, null)]
    [InlineData("AC3X", "S")]
    public void Par_misturado_ou_incompleto_nao_chega_ao_envio(string tipo, string? pesagem)
    {
        var contrato = Contrato(tipo, pesagem, "40");
        var (versao, vinculos) = Entrada(contrato, "ACM-7-C");

        var erro = Assert.Throws<AcmR57BlockedException>(() => AcmR57Mapping.Criar(versao, vinculos));

        Assert.Equal("R57_INBOUND_SCENARIO_INVALID", erro.Message);
    }

    /// <summary>
    /// A regra de quais tipos existem mora num lugar so: quando entrar um terceiro, ele entra ali.
    /// </summary>
    [Theory]
    [InlineData("AC3P", true)]
    [InlineData("AC3S", true)]
    [InlineData("AC3", false)]
    [InlineData("ac3s", false)]
    [InlineData("", false)]
    [InlineData(null, false)]
    public void Lista_de_tipos_aprovados(string? tipo, bool aprovado)
        => Assert.Equal(aprovado, AcmInboundWindowOptions.TipoContratoAprovado(tipo));

    // ---------- o guarda de fio do protocolo ----------

    private static PreCadastroRecebimentoGuardianSet26 Protocolo(string tipo, string operacao) =>
        new(0, "FLX_RECEBIMENTO", "000000000007000002", "0020000104", null, "0000000007", 1,
            "ACM-7-C", Callback, [new(1000, tipo), new(1002, "3011"), new(1003, operacao)])
        { TransportadoraPreenchidaNoGuardian = true };

    /// <summary>
    /// No modo em que o agente completa a transportadora no Guardian - o nosso - o guarda de fio
    /// exigia campo 1000 == "AC3P" e campo 1003 == "10". Venda com operacao 40/50 batia nos dois.
    /// </summary>
    [Theory]
    [InlineData("AC3S", "40")]
    [InlineData("AC3S", "50")]
    [InlineData("AC3P", "10")]
    [InlineData("AC3P", "30")]
    public async Task Protocolo_de_venda_e_de_compra_passam_pelo_fio(string tipo, string operacao)
    {
        var handler = new Handler();

        await Client(handler).EnviarAsync(Protocolo(tipo, operacao), default);

        Assert.Equal(2, handler.Calls);
        using var corpo = JsonDocument.Parse(handler.Body!);
        var campos = corpo.RootElement.GetProperty("dadosProtocoloPreCadastro").GetProperty("camposAdicionais");
        Assert.Equal(tipo, campos.EnumerateArray().Single(c => c.GetProperty("numero").GetInt32() == 1000)
            .GetProperty("valor").GetString());
        Assert.Equal(operacao, campos.EnumerateArray().Single(c => c.GetProperty("numero").GetInt32() == 1003)
            .GetProperty("valor").GetString());
    }

    /// <summary>
    /// A ABERTURA NAO VIROU TEXTO LIVRE: o tipo continua tendo de estar na lista, e a operacao
    /// continua tendo de ter forma de codigo do SAP. Um rotulo digitado ali nao passa.
    /// </summary>
    [Theory]
    [InlineData("AC3X", "40")]
    [InlineData("PENDENTE", "40")]
    [InlineData("AC3S", "ENTRADA")]
    [InlineData("AC3S", "4O")]
    [InlineData("AC3S", "12345")]
    [InlineData("AC3S", "-1")]
    [InlineData("AC3S", " 40")]
    public async Task Fio_recusa_tipo_fora_da_lista_e_operacao_sem_forma(string tipo, string operacao)
    {
        var handler = new Handler();

        await Assert.ThrowsAsync<GuardianHttpException>(() =>
            Client(handler).EnviarAsync(Protocolo(tipo, operacao), default));

        Assert.Equal(0, handler.Calls);
    }

    // ---------- a numeracao que o Guardian aceita hoje ----------

    private static PreCadastroRecebimentoGuardianSet26 ProtocoloAtual(
        params CampoAdicionalGuardianSet26[] campos) =>
        new(0, "FLX_RECEBIMENTO", "000000000007000002", "0020000101", null, "0000000008", 1,
            "ACM-8-C", Callback, campos)
        { TransportadoraPreenchidaNoGuardian = true };

    /// <summary>
    /// O PAYLOAD QUE O GUARDIAN ACEITOU: protocolo 98, contrato 0000000008, em 09/11/2026.
    /// 1000 = sentido da pesagem, 1001 = centro, 1003 = "0", 1006 = ambiente.
    /// A trinca de 25/10 (1000 tipo, 1002 centro, 1003 operacao) foi recusada no mesmo dia com
    /// 400 em "CodigoContrato" - e continua aceita AQUI porque outro fluxo ainda a monta.
    /// </summary>
    [Theory]
    [InlineData("S", "QAS120")]
    [InlineData("E", "QAS120")]
    [InlineData("S", "DEV110")]
    public async Task Numeracao_atual_passa_pelo_fio(string sentido, string ambiente)
    {
        var handler = new Handler();

        await Client(handler).EnviarAsync(ProtocoloAtual(
            new(1000, sentido), new(1001, "3011"), new(1003, "0"), new(1006, ambiente)), default);

        Assert.Equal(2, handler.Calls);
        using var corpo = JsonDocument.Parse(handler.Body!);
        var campos = corpo.RootElement.GetProperty("dadosProtocoloPreCadastro").GetProperty("camposAdicionais")
            .EnumerateArray().ToDictionary(c => c.GetProperty("numero").GetInt32(), c => c.GetProperty("valor").GetString());
        Assert.Equal(4, campos.Count);
        Assert.Equal(sentido, campos[1000]);
        Assert.Equal("3011", campos[1001]);
        Assert.Equal("0", campos[1003]);
        Assert.Equal(ambiente, campos[1006]);
    }

    /// <summary>
    /// SAO DUAS FORMAS NOMEADAS, nao "aceita qualquer coisa". No conjunto atual o 1000 e o
    /// SENTIDO - mandar o tipo de contrato ali nao passa, nem a operacao do SAP no 1003, nem
    /// misturar os numeros dos dois conjuntos.
    /// </summary>
    [Fact]
    public async Task Mistura_de_conjuntos_e_valor_fora_de_significado_nao_passam()
    {
        var casos = new[]
        {
            // 1000 com tipo de contrato na numeracao atual
            new CampoAdicionalGuardianSet26[] { new(1000, "AC3S"), new(1001, "3011"), new(1003, "0"), new(1006, "QAS120") },
            // a operacao do SAP no 1003 do conjunto atual
            [new(1000, "S"), new(1001, "3011"), new(1003, "40"), new(1006, "QAS120")],
            // ambiente vazio
            [new(1000, "S"), new(1001, "3011"), new(1003, "0"), new(1006, " ")],
            // numeros dos dois conjuntos ao mesmo tempo
            [new(1000, "S"), new(1001, "3011"), new(1002, "3011"), new(1003, "0"), new(1006, "QAS120")],
            // centro no numero do outro conjunto
            [new(1000, "S"), new(1002, "3011"), new(1003, "0"), new(1006, "QAS120")],
            // sem o ambiente
            [new(1000, "S"), new(1001, "3011"), new(1003, "0")]
        };

        foreach (var campos in casos)
        {
            var handler = new Handler();
            await Assert.ThrowsAsync<GuardianHttpException>(() =>
                Client(handler).EnviarAsync(ProtocoloAtual(campos), default));
            Assert.Equal(0, handler.Calls);
        }
    }

    private static GuardianSet26HttpClient Client(Handler h)
    {
        var o = new GuardianHttpOptions
        {
            BaseUrl = new Uri("https://guardian.invalid"),
            Timeout = TimeSpan.FromSeconds(5),
            PreCadastroEndpoint = "/api/v1/Guardian/ProtocoloPreCadastro"
        };
        var http = new HttpClient(h);
        return new(http, o, new GuardianTokenClient(http, o, new Credenciais()));
    }

    private sealed class Credenciais : ICredenciaisGuardianSet26Provider
    {
        public Task<CredenciaisGuardianSet26> ObterAsync(CancellationToken ct)
            => Task.FromResult(new CredenciaisGuardianSet26("synthetic", "synthetic", "synthetic"));
    }

    private sealed class Handler : HttpMessageHandler
    {
        public int Calls;
        public string? Body;
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken ct)
        {
            Calls++;
            var auth = r.RequestUri!.AbsolutePath.EndsWith("CreateToken");
            if (!auth) Body = await r.Content!.ReadAsStringAsync(ct);
            return new(HttpStatusCode.OK)
            {
                Content = new StringContent(auth
                    ? "{\"token\":\"SYNTHETIC_NOT_A_CREDENTIAL\"}"
                    : "{\"id\":42,\"dataCadastro\":\"2026-11-09T12:00:00Z\"}", Encoding.UTF8, "application/json")
            };
        }
    }
}
