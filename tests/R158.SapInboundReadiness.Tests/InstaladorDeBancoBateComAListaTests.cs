using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A TERCEIRA COPIA DOS NOMES DE PAPEL, que ate 09/11/2026 ninguem conferia.
///
/// Os papeis existem escritos em dois lugares: em <see cref="AmbientesBanco"/>, que RECUSA o par
/// (banco, papel) desconhecido, e nos instaladores de deploy/qas-dev, que CRIAM os papeis no
/// cluster. Nada amarrava os dois. Se um nome divergir por uma letra, nao ha erro em lugar nenhum
/// na hora: o instalador cria "fugates_qas130_acm_app" e o servico recusa a partida citando um
/// par que, para quem le, parece certo.
///
/// Isso ficou caro justamente agora. Entre o QAS120 e o QAS130 so o sap-client separa os dois no
/// SAP (ver <see cref="AmbientesSap.Qas130"/>): um client trocado nao e recusa, e OUTRO AMBIENTE
/// APROVADO. O par (banco, papel) e a unica defesa que sobra - e uma defesa que depende de dois
/// arquivos concordarem nao vale nada sem um teste que force a concordancia.
///
/// Esta classe LE os instaladores do repositorio. Ela falha quando alguem renomear um papel num
/// lado so, inclusive quando o rename estiver certo e a lista e que ficou velha.
/// </summary>
public sealed class InstaladorDeBancoBateComAListaTests
{
    public static TheoryData<string, string> Instaladores() => new()
    {
        { "criar-banco-qas.sh",    "QAS120" },
        { "criar-banco-qas130.sh", "QAS130" },
    };

    [Theory]
    [MemberData(nameof(Instaladores))]
    public void O_instalador_cria_exatamente_os_papeis_da_lista(string arquivo, string ambiente)
    {
        var script = LerInstalador(arquivo);
        var esperado = AmbientesBanco.PorNome(ambiente)!;

        Assert.Equal(
            esperado.Papeis.OrderBy(p => p, StringComparer.Ordinal),
            PapeisCriados(script).OrderBy(p => p, StringComparer.Ordinal));
    }

    [Theory]
    [MemberData(nameof(Instaladores))]
    public void O_instalador_cria_o_banco_da_lista(string arquivo, string ambiente)
    {
        var script = LerInstalador(arquivo);
        var esperado = AmbientesBanco.PorNome(ambiente)!;

        // O nome do banco e o default de uma variavel de ambiente, nunca um literal espalhado.
        Assert.Matches($@"^DB_(QAS|130)=""\$\{{DB_(QAS|130):-{Regex.Escape(esperado.Banco)}\}}""$",
            LinhaQueDefineOBanco(script));
    }

    /// <summary>
    /// O DONO NAO E PAPEL DE APLICACAO, e nao pode virar um por descuido. Ele e so dono - nunca
    /// cliente - e nasce sem senha de proposito; se o nome dele aparecesse na lista de
    /// <see cref="AmbientesBanco"/>, uma cadeia de conexao com o dono passaria pela guarda.
    /// </summary>
    [Theory]
    [MemberData(nameof(Instaladores))]
    public void O_dono_nao_esta_entre_os_papeis_de_aplicacao(string arquivo, string ambiente)
    {
        var script = LerInstalador(arquivo);
        var dono = Regex.Match(script, @"^DONO_(?:QAS|130)=""\$\{DONO_(?:QAS|130):-([a-z0-9_]+)\}""$",
            RegexOptions.Multiline).Groups[1].Value;

        Assert.EndsWith("_owner", dono, StringComparison.Ordinal);
        Assert.DoesNotContain(dono, PapeisCriados(script));
        Assert.False(AmbientesBanco.PorNome(ambiente)!.TemPapel(dono));
    }

    /// <summary>
    /// OS PAPEIS DE UM AMBIENTE NAO APARECEM COMO PAPEL CRIADO NO INSTALADOR DO OUTRO.
    ///
    /// Os dois instaladores CITAM os papeis alheios - um como coluna "espelhado", o outro na lista
    /// de quem nao pode alcancar o banco novo -, e citar e necessario. Criar nao: um papel do
    /// QAS120 criado pelo instalador do QAS130 receberia CONNECT no banco novo e apagaria a unica
    /// defesa que separa os dois ambientes.
    /// </summary>
    [Fact]
    public void Nenhum_instalador_cria_papel_do_outro_ambiente()
    {
        var doQas120 = PapeisCriados(LerInstalador("criar-banco-qas.sh"));
        var doQas130 = PapeisCriados(LerInstalador("criar-banco-qas130.sh"));

        Assert.Empty(doQas120.Intersect(doQas130, StringComparer.Ordinal));
        Assert.All(doQas130, p => Assert.False(AmbientesBanco.Qas120.TemPapel(p)));
        Assert.All(doQas120, p => Assert.False(AmbientesBanco.Qas130.TemPapel(p)));
        Assert.All(doQas120.Concat(doQas130), p => Assert.False(AmbientesBanco.Dev110.TemPapel(p)));
    }

    /// <summary>
    /// A CONFERENCIA DO pg_authid CONTINUA NOS DOIS, e este teste existe por uma razao concreta.
    ///
    /// Em 06/11/2026 a validacao lia rolpassword de pg_roles, que devolve a constante '********'
    /// para TODO papel - era um verificador que nunca reprova, e ele disse "VALIDADO: 0
    /// pendencia(s)" sobre um banco cujos papeis nao autenticavam. A correcao foi trocar para
    /// pg_authid. Como o instalador do QAS130 e uma COPIA do outro, a correcao agora existe em
    /// duas copias; se alguem desfizer numa, o ambiente novo volta a nascer com a mentira.
    /// </summary>
    [Theory]
    [MemberData(nameof(Instaladores))]
    public void A_senha_e_conferida_em_pg_authid_e_nao_em_pg_roles(string arquivo, string ambiente)
    {
        var script = LerInstalador(arquivo);

        Assert.Contains("rolpassword is not null from pg_authid", script, StringComparison.Ordinal);
        Assert.DoesNotContain("rolpassword is not null from pg_roles", script, StringComparison.Ordinal);
        Assert.NotNull(AmbientesBanco.PorNome(ambiente));
    }

    /// <summary>
    /// NENHUMA SENHA NO ARQUIVO. Os papeis nascem com LOGIN e sem senha, e quem as define e o
    /// operador pelo "\password" do psql, que pergunta sem ecoar e nao deixa no historico. Um
    /// "CREATE ROLE ... PASSWORD" aqui poria credencial no repositorio e na linha de comando.
    ///
    /// A regra e sobre a PALAVRA-CHAVE SQL, e nao sobre o texto "password": a primeira versao
    /// deste teste procurava "password" sem distinguir caso e reprovou os dois instaladores por
    /// causa do proprio "\password" que eles MANDAM usar - o caminho certo acusado como se fosse
    /// o errado. Por isso o padrao abaixo exige o PASSWORD depois de ROLE, e o teste tambem
    /// cobra a presenca do "\password", para a instrucao ao operador nao desaparecer calada.
    /// </summary>
    [Theory]
    [MemberData(nameof(Instaladores))]
    public void Nenhum_papel_nasce_com_senha(string arquivo, string ambiente)
    {
        var script = LerInstalador(arquivo);

        Assert.DoesNotMatch(@"(?i)\b(CREATE|ALTER)\s+ROLE\b[^\n]*\bPASSWORD\b", script);
        Assert.Matches(@"CREATE ROLE \$\w+ LOGIN""", script);
        Assert.Contains(@"\\password", script, StringComparison.Ordinal);
        Assert.NotNull(AmbientesBanco.PorNome(ambiente));
    }

    // ---------- leitura dos instaladores ----------

    /// <summary>Os papeis que o instalador CRIA: a primeira coluna da tabela PAPEIS.</summary>
    private static string[] PapeisCriados(string script)
    {
        var tabela = Regex.Match(script, @"^PAPEIS=\((.*?)^\)", RegexOptions.Singleline | RegexOptions.Multiline);
        Assert.True(tabela.Success, "a tabela PAPEIS=( ... ) nao foi encontrada no instalador");

        return Regex.Matches(tabela.Groups[1].Value, @"^\s*""([a-z0-9_]+)\|", RegexOptions.Multiline)
            .Select(m => m.Groups[1].Value)
            .ToArray();
    }

    private static string LinhaQueDefineOBanco(string script)
        => script.Split('\n').Select(l => l.TrimEnd('\r'))
            .Single(l => Regex.IsMatch(l, @"^DB_(QAS|130)="));

    private static string LerInstalador(string arquivo)
    {
        var caminho = Path.Combine(RaizDoRepositorio(), "deploy", "qas-dev", arquivo);
        Assert.True(File.Exists(caminho), $"instalador nao encontrado: {caminho}");
        return File.ReadAllText(caminho);
    }

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
