namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// NENHUMA TELA AFIRMA UM AMBIENTE ESCRITO.
///
/// O QUE ACONTECEU EM 09/11/2026. O desktop do QAS130 abriu com o titulo certo na barra -
/// "FugaTES — QAS130" - e, no mesmo instante, com "DEV110 — unificado" no rodape e
/// "Destino esperado: ... fugates_dev" no corpo. As duas primeiras linhas estavam UMA AO LADO DA
/// OUTRA no codigo: o titulo tinha sido convertido para derivar o ambiente em 05/11, e o rodape
/// duas linhas abaixo ficou com o literal. A correcao foi feita pela metade e ninguem viu, porque
/// enquanto so existia o DEV110 as duas diziam a verdade.
///
/// A varredura de ambiente (VarreduraAmbienteQas130Tests) NAO pegava esta familia: ela procura
/// arquivos que citam o QAS120 sem citar o QAS130, e estes citavam apenas o DEV. Por isso existe
/// esta segunda, com outra pergunta.
///
/// POR QUE E PIOR DO QUE PARECE. Um rotulo errado nao muda o destino - ele ENSINA o errado, e com
/// a autoridade da tela. O operador que le "fugates_dev" num desktop de QAS130 e depois precisa
/// decidir alguma coisa sobre banco vai decidir com essa informacao.
///
/// COMO ESTE TESTE FUNCIONA. Ele le os fontes do desktop e cobra que todo literal de ambiente em
/// STRING esteja na lista abaixo, com motivo. Acrescentar um rotulo novo com "DEV110" escrito
/// reprova; acrescentar deliberadamente - uma guarda, um identificador - exige escrever por que.
/// </summary>
public sealed class TelaNaoAfirmaAmbienteTests
{
    /// <summary>
    /// Os arquivos que PODEM conter o literal, e por que cada um. Nenhum deles e texto de tela.
    /// </summary>
    public static readonly (string Arquivo, string Motivo)[] Permitidos =
    [
        ("DesktopRuntime.cs",
         "GUARDA do runtime LEGADO, que so aceita fugates_dev/fugates_dev_app. Ele e a configuracao "
         + "do sistema anterior (cluster 5432) e e inerte quando o perfil unificado existe; o literal "
         + "e o que impede aquele caminho de abrir outro banco."),

        ("SingleCreateDatabaseProfileR139.cs",
         "GUARDA de perfil: recusa o banco e o papel do DEV no fluxo de criacao unitaria. O literal "
         + "e a propria regra."),

        ("CarrierDesktopComposition.cs",
         "Conferencia de IDENTIDADE no proprio servidor (select current_database()=...). Comparar "
         + "contra o nome esperado e o objetivo; derivar aqui seria conferir o valor contra ele mesmo."),

        ("UnifiedDesktopSession.cs",
         "Constante de RELEASE (DEV110-TOLEDO-RECEIPTS-MONITOR-...), que e um identificador de "
         + "versao publicado e nao uma afirmacao sobre o ambiente em que a janela esta."),

        ("UnifiedDesktopStartup.cs",
         "Nome do MUTEX que permite um unificado por vez na sessao do Windows. E unico de proposito: "
         + "a ponta local do tunel de leitura (18761) e a mesma para todos os ambientes, e dois "
         + "desktops abertos disputariam essa porta. Trocar o nome por ambiente afrouxaria a tranca "
         + "antes de alguem analisar o que acontece com o tunel - ver o comentario no arquivo."),
    ];

    [Fact]
    public void Todo_literal_de_ambiente_na_tela_esta_justificado()
    {
        var raiz = Path.Combine(RaizDoRepositorio(), "src", "FugaTES.WinForms");
        Assert.True(Directory.Exists(raiz), $"nao achei {raiz}");

        var encontrados = Directory.EnumerateFiles(raiz, "*.cs", SearchOption.AllDirectories)
            .Where(TemLiteralDeAmbienteForaDeComentario)
            .Select(Path.GetFileName)
            .OrderBy(a => a, StringComparer.Ordinal)
            .ToArray();

        var justificados = Permitidos.Select(p => p.Arquivo).OrderBy(a => a, StringComparer.Ordinal).ToArray();

        Assert.Equal(justificados, encontrados);
    }

    /// <summary>
    /// Toda justificativa tem de EXPLICAR, e nao rotular. Sem isto a lista vira o lugar onde se faz
    /// o teste passar - que e exatamente o oposto do que ela serve.
    /// </summary>
    [Fact]
    public void Toda_justificativa_explica()
        => Assert.All(Permitidos, p =>
        {
            Assert.False(string.IsNullOrWhiteSpace(p.Arquivo));
            Assert.True(p.Motivo.Length > 80, $"{p.Arquivo}: o motivo precisa explicar, nao rotular");
        });

    /// <summary>
    /// E o caminho POSITIVO: existe de fato uma forma derivada, e ela nao nomeia outro ambiente
    /// quando nao sabe. Sem esta conferencia, "nenhum literal" seria satisfeito apagando os rotulos.
    /// </summary>
    [Fact]
    public void Existe_a_forma_derivada_e_ela_admite_nao_saber()
    {
        var fonte = File.ReadAllText(Path.Combine(
            RaizDoRepositorio(), "src", "FugaTES.WinForms", "Runtime", "AmbienteDesktop.cs"));

        Assert.Contains("public static string Banco", fonte, StringComparison.Ordinal);
        Assert.Contains("public static string BancoNaTela", fonte, StringComparison.Ordinal);
        // A frase neutra: quando o ambiente nao e identificado, nenhum banco e nomeado.
        Assert.Contains("o banco deste ambiente", fonte, StringComparison.Ordinal);
        Assert.Contains("ambiente não identificado", fonte, StringComparison.Ordinal);
    }

    private static bool TemLiteralDeAmbienteForaDeComentario(string caminho)
        => File.ReadLines(caminho)
            .Where(l => !l.TrimStart().StartsWith("//", StringComparison.Ordinal))
            .Any(l => Regex().IsMatch(l));

    private static System.Text.RegularExpressions.Regex Regex()
        => new("\"[^\"]*(DEV110|fugates_dev)[^\"]*\"");

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
