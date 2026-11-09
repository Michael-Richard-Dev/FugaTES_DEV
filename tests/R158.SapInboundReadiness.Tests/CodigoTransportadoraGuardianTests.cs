using System.Text.Json;
using FugaTES.Callback.Http;

namespace FugaTES.Testes;

/// <summary>
/// O IdTransportadora DA PESAGEM E CODIGO DO GUARDIAN, E PODE SER ALFANUMERICO.
///
/// A pesagem 0030425, de 09/11/2026, trouxe "FU000002" e foi recusada na porta, porque o campo
/// era validado como ^[0-9]+$. O operador confirmou: "FU000002 e codigo valido do Guardian".
///
/// TERCEIRA VEZ DA MESMA FAMILIA. Antes dela: o IdAgendamento ("ACM-6-D", 08/11) e o IdParceiro
/// ("FU000004", 08/11). Em todas, o cadastro do Guardian usa codigo alfanumerico e a nossa regra
/// exigia digitos - nao era digitacao errada do outro lado, era a nossa regra errada para esta
/// integracao.
///
/// E O CAMPO E LIDO E DESCARTADO: nao vai ao SAP, nao e gravado, nao liga nada. A unica coisa
/// que a validacao de digitos fazia era derrubar a pesagem inteira.
/// </summary>
public sealed class CodigoTransportadoraGuardianTests
{
    /// <summary>
    /// O payload REAL da pesagem 0030425, como o Guardian enviou - inclusive as quatro entradas
    /// de qualidade vazias e o campo "Ambiente" dentro do item, que nao existia antes.
    /// </summary>
    private static string Pesagem(string idTransportadora) => $$"""
    {"SistemaBalanca":"Toledo","DataPesagem":"09/11/2026 10:59:14","TipoPesagem":"E","IdPesagem":"0030425",
     "UsuarioPesagem":"andreia.strapasson","UsuarioClassificacao":"","IdPlanejamento":"","Centro":"3011",
     "IdAgendamento":"ACM-6-D","IdTransportadora":{{JsonSerializer.Serialize(idTransportadora)}},
     "PesoBruto":"45000,0","PesoTara":"10000,0","Material":"7000000",
     "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
     "NomeMotorista":"CARLOS LUIZ VIVIAN","CpfMotorista":"38620618920","Placa":"IRY1D70","Observacao":"",
     "to_QualidPes":[{"Tipo":"UMIDADE","ValorAferido":"12,0"},{"Tipo":"IMPUREZA","ValorAferido":"0,6"},
       {"Tipo":"AVARIADOS","ValorAferido":"3,0"},{"Tipo":"PARTIDOS_QUEBRADOS","ValorAferido":"15,0"},
       {"Tipo":"VERDES","ValorAferido":"4,0"},{"Tipo":"","ValorAferido":""},{"Tipo":"","ValorAferido":""},
       {"Tipo":"","ValorAferido":""},{"Tipo":"","ValorAferido":""}],
     "to_Pesagem":[{"Indice":1,"NrIndiceTotal":1,"ContratoACM":"0000000006","IdParceiro":"FU000004",
       "ParceiroNome":"AGRO PECUARIA FUGA LTDA","ParceiroCpfCnpj":"","IdParceiroEntrega":"0",
       "ParceiroEntregaNome":"","ObservacaoPesagem":"","PercentualDesdobro":"100",
       "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
       "ChaveAcessoNFe":"43261089732986000289550010001015591108003515","Ambiente":"QAS120"}]}
    """;

    private static ToledoPesagemCallbackDto Ler(string idTransportadora)
    {
        using var doc = JsonDocument.Parse(Pesagem(idTransportadora));
        return ToledoPesagemCallbackDto.Deserializar(doc.RootElement);
    }

    /// <summary>
    /// A pesagem que foi recusada em 09/11/2026 entra como veio.
    /// </summary>
    [Fact]
    public void A_pesagem_0030425_entra()
    {
        var pesagem = Ler("FU000002");

        Assert.Equal("0030425", pesagem.IdPesagem);
        Assert.Equal("3011", pesagem.Centro);
        Assert.Equal("E", pesagem.TipoPesagem);
        Assert.Equal("FU000004", pesagem.Pesagens[0].IdParceiro);
        Assert.Equal("0000000006", pesagem.Pesagens[0].ContratoACM);
    }

    [Theory]
    [InlineData("FU000002")]      // o caso real de 09/11/2026
    [InlineData("14300001")]      // numerico continua valendo
    [InlineData("TRANSP-01")]
    [InlineData("TRANSP_01")]
    [InlineData("TRANSP.01")]
    [InlineData("")]              // ausente continua aceito: o campo e opcional
    [InlineData("   ")]           // branco tambem: em campo opcional, branco e ausente
    public void Codigo_de_transportadora_do_guardian_entra(string codigo)
        => Assert.Equal("0030425", Ler(codigo).IdPesagem);

    /// <summary>
    /// A FORMA CONTINUA EXIGIDA. Sem isto o campo viraria texto livre, e um rotulo digitado na
    /// balanca entraria em silencio num campo que nem usamos - o pior dos dois mundos.
    /// </summary>
    [Theory]
    [InlineData("FU 000002")]
    [InlineData(" FU000002")]
    [InlineData("-FU000002")]
    [InlineData("FU/000002")]
    [InlineData("TRANSPORTADORA BOA")]
    public void O_que_nao_tem_forma_de_codigo_e_recusado(string codigo)
    {
        var erro = Assert.Throws<ArgumentException>(() => Ler(codigo));

        Assert.Equal("IdTransportadora", erro.ParamName);
    }

    /// <summary>
    /// O CAMPO CHEGA AO SAP, e vai como veio do Guardian.
    ///
    /// Eu afirmei o contrario em 09/11/2026 - "e lido e descartado, nao vai ao SAP" - por ter
    /// lido so o "_ = Identifier(...)" do receptor. Era a MESMA REGRA EM DUAS COPIAS: o
    /// ToledoSapODataPayload projeta o IdTransportadora e tambem exigia digitos. A pesagem 0030426
    /// correlacionou com o contrato 7, virou trabalho de saida e parou ali, com
    /// SAP_IDENTIFIER_INVALID_IDTRANSPORTADORA e postIniciado=false - o POST nem comecou.
    ///
    /// Decisao do operador no mesmo dia: "tem que ir o IdTransportadora que esta vindo do
    /// Guardian, normal".
    /// </summary>
    [Theory]
    [InlineData("FU000002")]
    [InlineData("14300001")]
    public void O_codigo_da_transportadora_chega_ao_SAP_como_veio(string codigo)
    {
        var preparado = FugaTES.Integracao.SAP.Http.ToledoSapODataPayload.Prepare(
            Pesagem(codigo), new("America/Sao_Paulo"));

        using var json = JsonDocument.Parse(preparado.Json);
        Assert.Equal(codigo, json.RootElement.GetProperty("IdTransportadora").GetString());
    }

    /// <summary>
    /// A FORMA CONTINUA EXIGIDA TAMBEM NA SAIDA: rotulo com espaco nao vira identificador do SAP
    /// so porque o campo deixou de exigir digitos.
    /// </summary>
    [Theory]
    [InlineData("TRANSPORTADORA BOA")]
    [InlineData("FU/000002")]
    public void Rotulo_sem_forma_de_codigo_continua_barrado_na_saida(string codigo)
        => Assert.Throws<FugaTES.Integracao.SAP.Http.ToledoSapPayloadException>(
            () => FugaTES.Integracao.SAP.Http.ToledoSapODataPayload.Prepare(
                Pesagem(codigo), new("America/Sao_Paulo")));

    /// <summary>
    /// O "Ambiente" dentro do item e campo NOVO no payload do Guardian, e nao derruba a pesagem:
    /// o item guarda o JSON cru como veio, e o que o receptor le e o conjunto que ele conhece.
    /// </summary>
    [Fact]
    public void Campo_novo_no_item_nao_derruba_a_pesagem()
    {
        var pesagem = Ler("FU000002");

        Assert.Contains("\"Ambiente\":\"QAS120\"", pesagem.Pesagens[0].DocumentoJson);
    }
}
