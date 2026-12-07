using FugaTES.Aplicacao.Modelos.Sd;
using FugaTES.Aplicacao.Servicos.Sd;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O lacre vai ao fim SEM o nosso rotulo; os campos automaticos vao COM o deles.
/// </summary>
/// <remarks>
/// <para>
/// O CASO REAL: remessa 80000347, ordem 235, setor 64 (acido graxo), em 03/12/2026. O texto que
/// veio da ordem tinha UMA linha - "VENDEDOR: BIOFUGA BANCO: ITAU - MARAU" - e nenhum dos nossos
/// rotulos. Todos os campos foram entao para o fim, cada um com o rotulo canonico, e a nota saiu
/// com "Lacres: LACRES: 123654,123654,123654." - o nosso rotulo duplicando o do operador.
/// </para>
/// <para>
/// A CAUSA e que estes dois campos, e so estes, vem da "Observacao" do Guardian, que e TEXTO
/// LIVRE: o operador digita o rotulo junto com o valor, porque o Guardian nao tem campo separado
/// para lacre de carga e de testemunha. Os outros quatro sao campos proprios da pesagem e chegam
/// como valor puro - sem o rotulo nosso, a nota teria "MIGUEL JUAREZ CLARO" e "65912373053"
/// soltos, sem dizer o que sao. Por isso a regra muda para dois e nao para os seis.
/// </para>
/// <para>
/// O QUE NAO MUDOU, e e a parte que mais custaria descobrir quebrada: o espaco que vem PRONTO
/// da ordem. Quando o cadastro traz "Lacres:" no texto, aquele rotulo e DELE, e preencher o
/// espaco em branco continua igual - ver <see cref="TextoNfeSdLacreRotuloTests"/>. Esta mudanca
/// vale so para a linha que NOS acrescentamos quando nao ha espaco nenhum.
/// </para>
/// </remarks>
public sealed class TextoNfeSdSemRotuloDeLacreTests
{
    /// <summary>O texto da ordem 235, como o SAP o devolveu em 03/12/2026. Uma linha so.</summary>
    private const string TextoDaOrdem235 = "VENDEDOR: BIOFUGA BANCO: ITAU - MARAU";

    /// <summary>A pesagem 0030468, como chegou do Guardian.</summary>
    private static ComplementoTextoNfeSd DaPesagem() => new(
        Lacre: "LACRES: 123654,123654,123654.",
        Testemunha: "LACRE: 123695,6985632., TESTE MICHAEL: 1266547,123654.",
        Placa: "JCO0I30RS", PlacaCarreta: "JBO0I30RS",
        Motorista: "MIGUEL JUAREZ CLARO", Cpf: "65912373053",
        TransportadoraCodigo: "14300001", TransportadoraNome: "Transporte Jabuti");

    /// <summary>O texto inteiro da remessa 80000347, como deve passar a sair.</summary>
    [Fact]
    public void A_remessa_80000347_sai_sem_os_dois_rotulos_de_lacre()
        => Assert.Equal(
            "VENDEDOR: BIOFUGA BANCO: ITAU - MARAU\n"
            + "LACRES: 123654,123654,123654.\n"
            + "LACRE: 123695,6985632., TESTE MICHAEL: 1266547,123654.\n"
            + "PLACAS: JCO0I30RS / JBO0I30RS\n"
            + "MOTORISTA: MIGUEL JUAREZ CLARO\n"
            + "CPF: 65912373053\n"
            + "TRANSPORTADORA: 14300001 - TRANSPORTE JABUTI",
            MapeadorTextoNfeSd.Compor(TextoDaOrdem235, DaPesagem()));

    /// <summary>Os dois rotulos que o operador mandou tirar, nomeados.</summary>
    [Fact]
    public void Nenhum_dos_dois_rotulos_de_lacre_e_escrito_por_nos()
    {
        var texto = MapeadorTextoNfeSd.Compor(TextoDaOrdem235, DaPesagem());

        Assert.DoesNotContain(TextoNfeSd.RotuloLacre, texto, StringComparison.Ordinal);
        Assert.DoesNotContain(TextoNfeSd.RotuloTestemunha, texto, StringComparison.Ordinal);
    }

    /// <summary>
    /// A REGRA 3 CONTINUA DE PE, e esta e a confusao que vale evitar: tirar o rotulo nao e
    /// descartar o dado. O valor segue indo ao fim, inteiro, com virgulas e ponto como vieram.
    /// </summary>
    [Fact]
    public void O_valor_do_lacre_continua_indo_inteiro_para_a_nota()
    {
        var texto = MapeadorTextoNfeSd.Compor(TextoDaOrdem235, DaPesagem());

        Assert.Contains("LACRES: 123654,123654,123654.", texto, StringComparison.Ordinal);
        Assert.Contains("TESTE MICHAEL: 1266547,123654.", texto, StringComparison.Ordinal);
    }

    /// <summary>
    /// Os quatro automaticos NAO perderam o rotulo. Escrito a parte porque e o erro mais
    /// provavel numa limpeza futura: alguem ve "lacre sem rotulo" e aplica aos seis.
    /// </summary>
    [Theory]
    [InlineData("PLACAS: JCO0I30RS / JBO0I30RS")]
    [InlineData("MOTORISTA: MIGUEL JUAREZ CLARO")]
    [InlineData("CPF: 65912373053")]
    [InlineData("TRANSPORTADORA: 14300001 - TRANSPORTE JABUTI")]
    public void Os_campos_automaticos_mantem_o_rotulo(string esperado)
        => Assert.Contains(esperado, MapeadorTextoNfeSd.Compor(TextoDaOrdem235, DaPesagem()),
            StringComparison.Ordinal);

    /// <summary>
    /// A linha da ordem continua intocada - regra 1. O PATCH substitui o texto INTEIRO, entao
    /// perder o vendedor aqui apagaria o vendedor na nota.
    /// </summary>
    [Fact]
    public void A_linha_que_veio_da_ordem_e_preservada()
        => Assert.StartsWith(TextoDaOrdem235,
            MapeadorTextoNfeSd.Compor(TextoDaOrdem235, DaPesagem()), StringComparison.Ordinal);

    /// <summary>
    /// O ESPACO PRONTO DA ORDEM NAO MUDOU. Com "Lacres:" vazio no texto, o valor entra NELE, e o
    /// rotulo que aparece e o da ordem. Sem este teste, uma leitura apressada da mudanca
    /// ("lacre nao tem mais rotulo") poderia levar alguem a tirar o preenchimento tambem.
    /// </summary>
    [Fact]
    public void Com_espaco_na_ordem_o_lacre_continua_entrando_nele()
    {
        var comEspaco = "VENDEDOR: BIOFUGA\nLacres:  Mot.:  CPF: ";
        var texto = MapeadorTextoNfeSd.Compor(comEspaco, new ComplementoTextoNfeSd(Lacre: "77881"));

        Assert.Contains("Lacres: 77881 Mot.:", texto, StringComparison.Ordinal);
        // E nao foi parar numa linha ao fim.
        Assert.DoesNotContain("\n77881", texto, StringComparison.Ordinal);
    }
}
