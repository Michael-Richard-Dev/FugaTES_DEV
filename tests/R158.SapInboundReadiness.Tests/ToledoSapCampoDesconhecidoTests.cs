using System.Text.Json;
using FugaTES.Integracao.SAP.Http;

namespace FugaTES.Testes;

/// <summary>
/// O QUE VAI AO SAP E EXATAMENTE O QUE ESTA DECLARADO, e nada do que o Guardian acrescentar.
///
/// Em 07/11/2026 o operador acrescentou o campo "Ambiente" ao template do Guardian - campo NOSSO,
/// para a devolutiva saber a qual ambiente responder. Ele viajou dentro de to_Pesagem ate o SAP,
/// que devolveu 400:
///
///     Property 'Ambiente' is invalid   (/IWCOR/CX_DS_EP_PROPERTY_ERROR)
///
/// A entidade OData do SAP tem forma FIXA e recusa propriedade desconhecida. Ate entao o Names()
/// so normalizava caixa e barrava duplicata; campo fora da lista passava direto. Agora sai.
///
/// Os dois lados importam: o campo estranho SOME, e nenhum dos declarados some junto.
/// </summary>
public sealed class ToledoSapCampoDesconhecidoTests
{
    private const string ComAmbiente = """
    {"SistemaBalanca":"Toledo","DataPesagem":"07/11/2026 18:50:11","TipoPesagem":"E","IdPesagem":"0030413",
     "UsuarioPesagem":"michael.bezerra","UsuarioClassificacao":"","IdPlanejamento":"","Centro":"3008",
     "IdAgendamento":"","IdTransportadora":"14300001","PesoBruto":"5000.0","PesoTara":"2000.0",
     "Material":"7000001","PesoAntesDesconto":"3000.0","PesoAposDesconto":"3000.0",
     "NomeMotorista":"MIGUEL JUAREZ CLARO","CpfMotorista":"65912373053","Placa":"MICHAELRICHARD","Observacao":"",
     "to_QualidPes":[{"Tipo":"UMIDADE","ValorAferido":"14.0"}],
     "to_Pesagem":[{"Indice":1,"NrIndiceTotal":1,"ContratoACM":"0000000005","IdParceiro":"20000091",
       "ParceiroNome":"WARPOL AGROINDUSTRIAL LTDA","ParceiroCpfCnpj":"","IdParceiroEntrega":"20000091",
       "ParceiroEntregaNome":"","ObservacaoPesagem":"","PercentualDesdobro":"100",
       "PesoAntesDesconto":"3000.0","PesoAposDesconto":"3000.0",
       "ChaveAcessoNFe":"43261102990334000690550010010090531345570734","Ambiente":"QAS120"}]}
    """;

    private static JsonElement Item()
    {
        var preparado = ToledoSapODataPayload.Prepare(ComAmbiente, new("America/Sao_Paulo"));
        using var doc = JsonDocument.Parse(preparado.Json);
        return doc.RootElement.GetProperty("to_Pesagem")[0].Clone();
    }

    [Fact]
    public void O_campo_Ambiente_nao_vai_ao_sap()
    {
        Assert.False(Item().TryGetProperty("Ambiente", out _));
        Assert.DoesNotContain("Ambiente",
            ToledoSapODataPayload.Prepare(ComAmbiente, new("America/Sao_Paulo")).Json, StringComparison.Ordinal);
    }

    /// <summary>
    /// E NENHUM DOS DECLARADOS SOME JUNTO. Sem isto a correcao poderia esvaziar o item inteiro e
    /// o teste acima continuaria passando.
    /// </summary>
    [Theory]
    [InlineData("Indice")]
    [InlineData("NrIndiceTotal")]
    [InlineData("ContratoACM")]
    [InlineData("IdParceiro")]
    [InlineData("ParceiroNome")]
    [InlineData("IdParceiroEntrega")]
    [InlineData("PercentualDesdobro")]
    [InlineData("PesoAntesDesconto")]
    [InlineData("PesoAposDesconto")]
    [InlineData("ChaveAcessoNFe")]
    public void Os_campos_declarados_continuam(string campo)
        => Assert.True(Item().TryGetProperty(campo, out _));
}
