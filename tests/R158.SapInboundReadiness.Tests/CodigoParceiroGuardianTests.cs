using System.Text.Json;
using FugaTES.Callback.Http;

namespace FugaTES.Testes;

/// <summary>
/// O IdParceiro DA PESAGEM E CODIGO DO GUARDIAN, E PODE SER ALFANUMERICO.
///
/// Em 08/11/2026 a pesagem 0030417 trouxe "FU000004" e foi recusada na porta, porque o campo era
/// validado como ^[0-9]+$. O operador confirmou: "FU000004 e codigo valido do Guardian". A regra
/// de digitos era a errada.
///
/// NAO VIROU TEXTO LIVRE. Este campo liga a pesagem ao contrato e tem forma: comeca por letra ou
/// digito, aceita ponto, hifen e sublinhado no meio. Espaco nao passa - "codigo" com espaco e
/// rotulo, e rotulo ja temos no IdAgendamento.
///
/// Ao SAP ele nem chega: a projecao de saida troca o IdParceiro pelo parceiro DO CONTRATO
/// (ToledoSapODataPayload, "Only the owner is projected"). O codigo do Guardian serve para ligar,
/// nao para enviar.
/// </summary>
public sealed class CodigoParceiroGuardianTests
{
    private static string Pesagem(string idParceiro) => $$"""
    {"SistemaBalanca":"Toledo","DataPesagem":"08/11/2026 11:07:32","TipoPesagem":"E","IdPesagem":"0030417",
     "UsuarioPesagem":"andreia.strapasson","UsuarioClassificacao":"","IdPlanejamento":"","Centro":"3011",
     "IdAgendamento":"ACM-6-D","IdTransportadora":"14300001",
     "PesoBruto":"45000,0","PesoTara":"10000,0","Material":"7000000",
     "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
     "NomeMotorista":"MOTORISTA","CpfMotorista":"00000000000","Placa":"IRY1D70","Observacao":"",
     "to_QualidPes":[{"Tipo":"UMIDADE","ValorAferido":"12,0"}],
     "to_Pesagem":[{"Indice":1,"NrIndiceTotal":1,"ContratoACM":"0000000006","IdParceiro":{{JsonSerializer.Serialize(idParceiro)}},
       "ParceiroNome":"AGRO PECUARIA FUGA LTDA","ParceiroCpfCnpj":"","IdParceiroEntrega":"0",
       "ParceiroEntregaNome":"","ObservacaoPesagem":"","PercentualDesdobro":"100",
       "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
       "ChaveAcessoNFe":"43261089732986000289550010001015591108003515"}]}
    """;

    private static ToledoPesagemCallbackDto Ler(string idParceiro)
    {
        using var doc = JsonDocument.Parse(Pesagem(idParceiro));
        return ToledoPesagemCallbackDto.Deserializar(doc.RootElement);
    }

    [Theory]
    [InlineData("FU000004")]       // o caso real de 08/11/2026
    [InlineData("0020000091")]     // numerico continua valendo
    [InlineData("20000091")]
    [InlineData("AGRO-01")]
    [InlineData("AGRO_01")]
    [InlineData("AGRO.01")]
    public void Codigo_do_guardian_entra(string codigo)
        => Assert.Equal(codigo, Ler(codigo).Pesagens[0].IdParceiro);

    /// <summary>
    /// O VALOR VAI COMO VEIO: sem padding, sem corte, sem trocar caixa. Ele e comparado com o do
    /// contrato na correlacao, e qualquer normalizacao aqui mudaria esse casamento em silencio.
    /// </summary>
    [Fact]
    public void O_codigo_nao_e_alterado_na_entrada()
        => Assert.Equal("FU000004", Ler("FU000004").Pesagens[0].IdParceiro);

    /// <summary>
    /// A forma continua exigida. Sem isto o campo viraria texto livre, e um rotulo digitado na
    /// balanca entraria como se fosse codigo de parceiro.
    /// </summary>
    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("FU 000004")]      // espaco no meio
    [InlineData(" FU000004")]      // espaco na frente
    [InlineData("-FU000004")]      // nao comeca por letra ou digito
    [InlineData("FU/000004")]      // barra nao e separador aceito
    [InlineData("PARCEIRO AGRO")]  // rotulo, nao codigo
    public void O_que_nao_tem_forma_de_codigo_e_recusado(string codigo)
    {
        var erro = Assert.Throws<ArgumentException>(() => Ler(codigo));

        Assert.Equal("IdParceiro", erro.ParamName);
    }
}
