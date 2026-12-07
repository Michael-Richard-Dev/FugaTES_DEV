using FugaTES.Aplicacao.Modelos.Sd;
using FugaTES.Aplicacao.Servicos.Sd;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// Tudo o que NOS escrevemos no texto da NF-e sai em CAIXA ALTA - rotulo e valor.
/// </summary>
/// <remarks>
/// <para>
/// O PEDIDO, de 04/12/2026: na remessa 80000347 a observacao do Guardian veio digitada pelo
/// operador em caixa mista ("Lacre: ...", "Teste Michael: ...") e a nota saiu assim. O operador
/// pediu caixa alta sempre, e que o rotulo abreviado "Mot.:" passasse a sair "MOTORISTA:".
/// </para>
/// <para>
/// ONDE A CAIXA ALTA E APLICADA, e e a parte que importa nao confundir: no <c>Limpar</c> do
/// mapeador, que e o funil por onde passam SO OS NOSSOS valores. O texto que veio da ordem de
/// venda nao passa por ali - a regra 1 continua intacta, e um "Lacres:" minusculo no cadastro
/// segue aparecendo minusculo na nota, porque aquele rotulo e DELE (ver
/// <see cref="TextoNfeSdLacreRotuloTests"/> e o teste do espaco pronto, mais abaixo).
/// </para>
/// <para>
/// E <c>ToUpperInvariant</c>, nao <c>ToUpper</c>: o host roda como servico no Linux, onde a
/// cultura do processo nao e a do operador. Com cultura turca, <c>ToUpper</c> transformaria o "i"
/// de "Jabuti" em "İ" (com ponto), e a nota fiscal sairia com um caractere que o SAP nao espera.
/// </para>
/// <para>
/// O ABREVIADO CONTINUA SENDO RECONHECIDO. "Mot.:" saiu da ESCRITA, nao da LEITURA: segue na
/// lista <see cref="TextoNfeSd.RotulosMotorista"/> porque e assim que o rotulo aparece no
/// cadastro do modelo 1. Tira-lo de la traria de volta o defeito da remessa 80003917
/// (05/11/2026): "Mot.:" vazio em cima e "MOTORISTA: FULANO" acrescentado no fim.
/// </para>
/// </remarks>
public sealed class TextoNfeSdCaixaAltaTests
{
    /// <summary>O caso que o operador nomeou: "Lacre" digitado na observacao sai "LACRE".</summary>
    [Fact]
    public void O_que_o_operador_digita_na_observacao_sai_em_caixa_alta()
        => Assert.Equal("LACRE: 123695", MapeadorTextoNfeSd.Compor(null,
            new ComplementoTextoNfeSd(Lacre: "Lacre: 123695")));

    /// <summary>O outro texto livre, a testemunha, pelo mesmo caminho.</summary>
    [Fact]
    public void A_testemunha_tambem_sai_em_caixa_alta()
        => Assert.Equal("TESTE MICHAEL: 1266547", MapeadorTextoNfeSd.Compor(null,
            new ComplementoTextoNfeSd(Testemunha: "Teste Michael: 1266547")));

    /// <summary>Os campos proprios da pesagem: rotulo canonico em caixa alta, valor idem.</summary>
    [Theory]
    [InlineData("MOTORISTA: MIGUEL JUAREZ CLARO")]
    [InlineData("CPF: 65912373053")]
    [InlineData("PLACAS: JCO0I30RS")]
    [InlineData("TRANSPORTADORA: 14300001 - TRANSPORTE JABUTI")]
    public void Os_campos_automaticos_saem_com_rotulo_e_valor_em_caixa_alta(string esperado)
        => Assert.Contains(esperado, MapeadorTextoNfeSd.Compor(null, new ComplementoTextoNfeSd(
            Placa: "jco0i30rs", Motorista: "Miguel Juarez Claro", Cpf: "65912373053",
            TransportadoraCodigo: "14300001", TransportadoraNome: "Transporte Jabuti")),
            StringComparison.Ordinal);

    /// <summary>
    /// O abreviado morreu na ESCRITA: sem espaco no texto da ordem, a linha que acrescentamos diz
    /// "MOTORISTA:", e nao "Mot.:". Era a segunda metade do pedido do operador.
    /// </summary>
    [Fact]
    public void A_linha_que_nos_acrescentamos_nunca_diz_Mot()
    {
        var texto = MapeadorTextoNfeSd.Compor("VENDEDOR: BIOFUGA",
            new ComplementoTextoNfeSd(Motorista: "Miguel Juarez Claro"));

        Assert.Equal("VENDEDOR: BIOFUGA\nMOTORISTA: MIGUEL JUAREZ CLARO", texto);
        Assert.DoesNotContain("Mot.", texto, StringComparison.Ordinal);
    }

    /// <summary>
    /// E continua VIVO na leitura. Este e o teste que impede a "limpeza" obvia de reabrir o
    /// defeito de 05/11/2026: com "Mot.:" no cadastro, o nome entra ALI, e nada e acrescentado
    /// ao fim.
    /// </summary>
    [Fact]
    public void Mot_no_cadastro_continua_sendo_o_espaco_do_motorista()
    {
        var texto = MapeadorTextoNfeSd.Compor("Mot.:  CPF: ",
            new ComplementoTextoNfeSd(Motorista: "Miguel Juarez Claro"));

        Assert.Equal("Mot.: MIGUEL JUAREZ CLARO CPF: ", texto);
        Assert.DoesNotContain("MOTORISTA:", texto, StringComparison.Ordinal);
    }

    /// <summary>
    /// REGRA 1: o texto da ordem nao passa pelo funil. O rotulo minusculo do cadastro fica
    /// minusculo - so o VALOR que pusemos nele subiu de caixa.
    /// </summary>
    [Fact]
    public void O_rotulo_que_veio_da_ordem_nao_muda_de_caixa()
    {
        var texto = MapeadorTextoNfeSd.Compor("Vendedor: Biofuga Banco: Itau - Marau\nPlacas: ",
            new ComplementoTextoNfeSd(Placa: "jco0i30rs"));

        Assert.StartsWith("Vendedor: Biofuga Banco: Itau - Marau", texto, StringComparison.Ordinal);
        Assert.EndsWith("Placas: JCO0I30RS", texto, StringComparison.Ordinal);
    }

    /// <summary>
    /// Os rotulos canonicos que ESCREVEMOS estao todos em caixa alta. Escrito a parte porque um
    /// rotulo novo acrescentado em minusculas passaria por todos os testes acima.
    /// </summary>
    [Theory]
    [InlineData(nameof(TextoNfeSd.RotuloPlaca))]
    [InlineData(nameof(TextoNfeSd.RotuloMotorista))]
    [InlineData(nameof(TextoNfeSd.RotuloCpf))]
    [InlineData(nameof(TextoNfeSd.RotuloTransportadora))]
    public void Os_rotulos_canonicos_estao_em_caixa_alta(string nome)
    {
        var valor = (string)typeof(TextoNfeSd).GetField(nome)!.GetValue(null)!;
        Assert.Equal(valor.ToUpperInvariant(), valor);
    }

    /// <summary>
    /// Caixa alta nao pode significar perder o dado: o valor sai inteiro, com os separadores
    /// como vieram.
    /// </summary>
    [Fact]
    public void A_caixa_alta_nao_mexe_em_numero_nem_separador()
        => Assert.Equal("LACRES: 123654,123654,123654.", MapeadorTextoNfeSd.Compor(null,
            new ComplementoTextoNfeSd(Lacre: "Lacres: 123654,123654,123654.")));
}
