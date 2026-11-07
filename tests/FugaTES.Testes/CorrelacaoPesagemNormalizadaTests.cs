using System.Reflection;
using Xunit;

namespace FugaTES.Testes;

/// <summary>
/// A CORRELACAO DA PESAGEM COMPARA IDENTIFICADORES NORMALIZADOS.
///
/// A pesagem volta do Guardian com o codigo DELE (material "7000001", parceiro "20000091"); o
/// contrato foi gravado com o identificador do SAP ("000000000007000001", "0020000091"). Como
/// texto cru eles nunca casam, e o item fica em H4_NOT_FOUND para sempre.
///
/// Medido em 07/11/2026, e e por isso que este teste existe: os 55 itens do DEV110 e o unico do
/// QAS120 estavam TODOS em H4_NOT_FOUND. Nenhuma pesagem foi correlacionada em ambiente nenhum,
/// em nenhum dia. O defeito e antigo; so apareceu quando o fluxo chegou ate este ponto.
///
/// O QUE ESTE TESTE E, E O QUE ELE NAO E. Ele le o SQL e confere que a normalizacao esta la.
/// Nao prova que a consulta devolve a linha certa - isso exige PostgreSQL, e a verificacao real
/// foi reenviar a pesagem e ver o estado mudar. O valor dele e impedir que a normalizacao seja
/// removida sem querer, e ele FALHA se ela for: foi conferido rodando contra a versao anterior do
/// SQL, que nao passava.
/// </summary>
public sealed class CorrelacaoPesagemNormalizadaTests
{
    private static string H4Sql()
    {
        var tipo = typeof(FugaTES.Persistencia.Recebimento.RegistroPesagemToledoPostgreSql);
        var campo = tipo.GetField("H4Sql", BindingFlags.NonPublic | BindingFlags.Static)
            ?? throw new InvalidOperationException("H4Sql saiu de RegistroPesagemToledoPostgreSql.");
        return (string)campo.GetRawConstantValue()!;
    }

    [Theory]
    [InlineData("Material")]
    [InlineData("IdParceiro")]
    public void Os_dois_lados_do_identificador_sao_normalizados(string campo)
    {
        var sql = H4Sql();

        // Os DOIS lados: normalizar so um deixaria o defeito de pe ao contrario.
        Assert.Contains($"ltrim(v.payload_contrato->>'{campo}','0')", sql, StringComparison.Ordinal);
        // E a comparacao crua tem de ter sumido.
        Assert.DoesNotContain($"v.payload_contrato->>'{campo}'=@", sql, StringComparison.Ordinal);
    }

    /// <summary>
    /// Vazio depois de tirar os zeros nao e identificador: sem esta guarda um "0000" de um lado
    /// casaria com "0" do outro, e a correlacao ligaria pesagem a contrato errado.
    /// </summary>
    [Fact]
    public void Identificador_que_zera_nao_correlaciona()
    {
        var sql = H4Sql();

        Assert.Contains("ltrim(@material,'0')<>''", sql, StringComparison.Ordinal);
        Assert.Contains("ltrim(@parceiro,'0')<>''", sql, StringComparison.Ordinal);
    }

    /// <summary>
    /// A MESMA COMPARACAO EXISTE EM DOIS LUGARES, e em 07/11/2026 eu corrigi so um: o SQL passou a
    /// achar o contrato e a conferencia em C#, vinte linhas abaixo, reprovou em seguida. O estado
    /// saiu de H4_NOT_FOUND para H4_UNVERIFIED - que parece progresso e nao e.
    ///
    /// Estes casos exercitam a LOGICA, nao o texto do SQL.
    /// </summary>
    [Theory]
    // O caso real: codigo do Guardian contra identificador do SAP.
    [InlineData("000000000007000001", "7000001", true)]
    [InlineData("0020000091", "20000091", true)]
    [InlineData("7000001", "7000001", true)]
    // Identificadores diferentes continuam diferentes.
    [InlineData("000000000007000001", "7000002", false)]
    [InlineData("0020000091", "20000910", false)]
    // Zero nao e identificador: sem a guarda de comprimento, estes casariam.
    [InlineData("0000", "0", false)]
    [InlineData("0", "000", false)]
    [InlineData("", "", false)]
    [InlineData(null, null, false)]
    [InlineData(null, "7000001", false)]
    // Zero a esquerda no MEIO do valor nao e afetado.
    [InlineData("A0001", "A0001", true)]
    public void O_mesmo_identificador_em_formas_diferentes(string? contrato, string? pesagem, bool mesmo)
        => Assert.Equal(mesmo,
            FugaTES.Persistencia.Recebimento.RegistroPesagemToledoPostgreSql.MesmoIdentificador(contrato, pesagem));

    /// <summary>
    /// O centro NAO entra na normalizacao: ele tem quatro digitos e nao e preenchido com zeros a
    /// esquerda. Normaliza-lo faria "0300" casar com "300", que sao centros diferentes.
    /// </summary>
    [Fact]
    public void O_centro_continua_na_comparacao_exata()
    {
        var sql = H4Sql();

        Assert.Contains("v.payload_contrato->>'Centro'=@centro", sql, StringComparison.Ordinal);
        Assert.DoesNotContain("ltrim(v.payload_contrato->>'Centro'", sql, StringComparison.Ordinal);
    }
}
