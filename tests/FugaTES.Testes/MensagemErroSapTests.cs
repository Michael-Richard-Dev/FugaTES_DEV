using FugaTES.Integracao.SAP.Http;
using Xunit;

namespace FugaTES.Testes;

/// <summary>
/// A MENSAGEM DE ERRO DO SAP PRECISA CHEGAR A QUEM LE O REGISTRO.
///
/// Em 07/11/2026 a pesagem do QAS120 foi recusada pelo SAP com 400, e o registro guardava
/// "RejeicaoHttp 400" e mais nada: sabia-se QUE o SAP recusou e nunca POR QUE. O corpo da
/// resposta estava na mao, em response.Body, e era descartado - quarto ponto cego do mesmo tipo
/// no mesmo dia.
///
/// O que estes casos fixam: o texto sai do &lt;message&gt; do XML ou do error.message.value do
/// JSON, vem normalizado, e e CORTADO - o registro de auditoria nao e lugar para documento
/// inteiro.
/// </summary>
public sealed class MensagemErroSapTests
{
    [Fact]
    public void Erro_em_xml_do_odata()
        => Assert.Equal("Parceiro de entrega 20000091 nao cadastrado.",
            DocumentoToledoSapGateway.MensagemSap(
                "<?xml version=\"1.0\"?><error><code>ZACM/001</code>"
                + "<message xml:lang=\"pt\">Parceiro de entrega 20000091 nao cadastrado.</message></error>"));

    [Fact]
    public void Erro_em_json_do_odata()
        => Assert.Equal("Material 7000001 invalido para o centro 3008.",
            DocumentoToledoSapGateway.MensagemSap(
                "{\"error\":{\"code\":\"ZACM/002\",\"message\":{\"lang\":\"pt\",\"value\":\"Material 7000001 invalido para o centro 3008.\"}}}"));

    /// <summary>Quebra de linha e indentacao do SAP viram espaco simples: o registro e uma linha.</summary>
    [Fact]
    public void Espaco_e_quebra_de_linha_sao_normalizados()
        => Assert.Equal("Erro em duas linhas.",
            DocumentoToledoSapGateway.MensagemSap("<error><message>Erro\n   em duas\tlinhas.</message></error>"));

    /// <summary>Sem &lt;message&gt; nem value, o corpo cru serve - e melhor do que nada.</summary>
    [Fact]
    public void Corpo_sem_formato_conhecido_vira_o_proprio_texto()
        => Assert.Equal("500 Internal Server Error",
            DocumentoToledoSapGateway.MensagemSap("  500 Internal Server Error  "));

    /// <summary>Corpo grande e cortado: auditoria nao guarda documento.</summary>
    [Fact]
    public void Texto_longo_e_cortado_em_300()
    {
        var texto = DocumentoToledoSapGateway.MensagemSap("<message>" + new string('x', 5000) + "</message>");

        Assert.NotNull(texto);
        Assert.Equal(300, texto!.Length);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("<message>   </message>")]
    public void Corpo_vazio_nao_inventa_mensagem(string? body)
        => Assert.Null(DocumentoToledoSapGateway.MensagemSap(body));
}
