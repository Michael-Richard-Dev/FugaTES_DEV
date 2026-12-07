using FugaTES.Aplicacao.Configuracao;
using FugaTES.HostIntegracao.Mm;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O DIRETORIO DE ESTADO QUE O MOTOR MM ACEITA E O DO AMBIENTE DELE.
///
/// O QUE ESTA CLASSE IMPEDE. Ate 10/11/2026 MmLinuxOptions.Validate conferia isso com um
/// TERNARIO: DEV110 exigia /var/lib/fugates-mm e "qualquer outro" exigia
/// /var/lib/fugates-mm-qas. Com dois ambientes estava certo; com o QAS130 o "qualquer outro"
/// passou a inclui-lo e a exigir dele o diretorio DO QAS120.
///
/// O CUSTO REAL. O motor MM do QAS130 recusou a partida quatro vezes seguidas. O instalador
/// grava "/var/lib/fugates-mm-qas130" - MM_DIR_PADRAO segue o SUF_UNIDADE, como a unidade e as
/// credenciais -, este Validate exigia "-qas", e o journal dizia apenas
/// CARRIER_LINUX_STARTUP_FAILED: Validate roda na COMPOSICAO, antes do worker, e o
/// MM_VM_STOPPED_SAFE que diria o codigo nunca chega a ser alcancado. Gastei tres hipoteses
/// erradas - modo do arquivo, politica faltando, LoadCredential ausente - antes de ler o que o
/// Validate exigia.
///
/// E ERA A MESMA REGRA EM DUAS COPIAS: o valor certo ja estava na quinta coluna de
/// MmRetryPolicyFile, que a API privada de leitura ja consultava.
/// </summary>
public sealed class DiretorioDeEstadoMmTests
{
    private static MmLinuxOptions Opcoes(AmbienteBanco banco, string diretorio)
    {
        var sap = AmbientesSap.Aprovados.First(x => x.Nome == banco.Nome);
        return new MmLinuxOptions
        {
            // Enabled=false de proposito: Validate confere o diretorio ANTES de sair, e assim o
            // teste mede so o diretorio, sem precisar das referencias de cutover.
            Enabled = false,
            SapOrigin = sap.Origem,
            SapClient = sap.SapClient,
            Database = banco.Banco,
            Role = banco.PapelMm,
            StateDirectory = diretorio,
        };
    }

    /// <summary>Cada ambiente aceita o diretorio que o instalador dele realmente grava.</summary>
    [Theory]
    [InlineData("DEV110", "/var/lib/fugates-mm")]
    // "-qas", sem numero: segue o SUF_UNIDADE da unidade do QAS120.
    [InlineData("QAS120", "/var/lib/fugates-mm-qas")]
    [InlineData("QAS130", "/var/lib/fugates-mm-qas130")]
    public void O_ambiente_aceita_o_proprio_diretorio(string ambiente, string diretorio)
        => Opcoes(AmbientesBanco.PorNome(ambiente)!, diretorio).Validate();

    /// <summary>
    /// E RECUSA O DE OUTRO AMBIENTE. Esta e a metade que prende o ternario: com ele, o QAS130
    /// recebendo "/var/lib/fugates-mm-qas" PASSAVA - e era justamente o cruzamento.
    /// </summary>
    [Theory]
    [InlineData("QAS130", "/var/lib/fugates-mm-qas")]
    [InlineData("QAS130", "/var/lib/fugates-mm")]
    [InlineData("QAS120", "/var/lib/fugates-mm-qas130")]
    [InlineData("QAS120", "/var/lib/fugates-mm")]
    [InlineData("DEV110", "/var/lib/fugates-mm-qas")]
    [InlineData("DEV110", "/var/lib/fugates-mm-qas130")]
    public void O_ambiente_recusa_o_diretorio_de_outro(string ambiente, string diretorio)
        => Assert.Equal("MM_STATE_DIRECTORY_INVALID",
            Assert.Throws<InvalidOperationException>(
                () => Opcoes(AmbientesBanco.PorNome(ambiente)!, diretorio).Validate()).Message);

    /// <summary>
    /// O VALOR EXIGIDO E O DA TABELA, para as duas copias nao se separarem de novo.
    /// </summary>
    [Fact]
    public void O_diretorio_exigido_e_o_da_tabela()
    {
        // SO OS QUE JA TEM PAR SAP. O Opcoes monta MmLinuxOptions, que exige origem e client, e
        // o PRD ainda nao tem par (AmbientesSap.AguardandoPar). Isto nao afrouxa o teste: o
        // caminho de observacao do PRD continua coberto por CaminhosMmPorAmbienteTests, que nao
        // precisa do SAP. Quando o par produtivo entrar, o PRD cai aqui sozinho.
        foreach (var banco in AmbientesBanco.Aprovados.Where(b => AmbientesSap.TemPar(b.Nome)))
            Opcoes(banco, MmRetryPolicyFile.ObservationDirectoryFor(banco)).Validate();
    }

    /// <summary>
    /// E O Validate NAO ESCOLHE MAIS SOZINHO. Conferido no fonte: o que nao pode voltar e o
    /// caminho do QAS escrito DENTRO de uma comparacao - a forma do ternario.
    /// </summary>
    [Fact]
    public void O_Validate_le_a_tabela_e_nao_decide_por_conta_propria()
    {
        var fonte = File.ReadAllText(Path.Combine(
            RaizDoRepositorio(), "src", "FugaTES.HostIntegracao", "Mm", "MmLinuxOptions.cs"));

        Assert.Contains("MmRetryPolicyFile.ObservationDirectoryFor", fonte, StringComparison.Ordinal);
        Assert.DoesNotContain(":\"/var/lib/fugates-mm-qas\"", fonte, StringComparison.Ordinal);
        Assert.DoesNotContain(": \"/var/lib/fugates-mm-qas\"", fonte, StringComparison.Ordinal);
    }


    /// <summary>
    /// NENHUM CAMINHO DE AMBIENTE ESCOLHIDO POR TERNARIO, EM LUGAR NENHUM DO FONTE.
    ///
    /// Em 10/11/2026 o mesmo ternario DEV110-ou-senao apareceu QUATRO vezes: Program.cs
    /// (runtime.json), DevUnifiedReadApi (diretorio de observacao), MmLinuxOptions.Validate
    /// (diretorio de estado) e MmRetryCommandComposition (snapshot que o botao Reenviar mostra).
    /// Com dois ambientes todos estavam certos; o terceiro ambiente transformou cada um num
    /// defeito SILENCIOSO, porque o valor entregue e valido - e o do QAS120.
    ///
    /// Esta varredura e o que impede a quinta: ela olha o fonte inteiro, e nao o arquivo que eu
    /// me lembrei de conferir.
    /// </summary>
    [Fact]
    public void Nenhum_arquivo_do_fonte_escolhe_caminho_de_ambiente_por_ternario()
    {
        var raiz = Path.Combine(RaizDoRepositorio(), "src");
        var suspeitos = new List<string>();

        foreach (var arquivo in Directory.EnumerateFiles(raiz, "*.cs", SearchOption.AllDirectories))
        {
            var texto = File.ReadAllText(arquivo);
            // Sem espacos para nao depender do estilo: a forma e "Dev110?" ou "Dev110)?" seguida,
            // na mesma expressao, de um caminho de diretorio de ambiente.
            var compacto = texto.Replace(" ", "").Replace("\r", "").Replace("\n", "");
            var i = 0;
            while ((i = compacto.IndexOf("Dev110?", i, StringComparison.Ordinal)) >= 0)
            {
                var trecho = compacto.Substring(i, Math.Min(200, compacto.Length - i));
                if (trecho.Contains("\"/var/lib/", StringComparison.Ordinal) ||
                    trecho.Contains("\"/etc/fugates/", StringComparison.Ordinal) ||
                    trecho.Contains("\"/run/credentials/", StringComparison.Ordinal) ||
                    trecho.Contains("\"/home/michael/", StringComparison.Ordinal))
                    suspeitos.Add(Path.GetRelativePath(raiz, arquivo));
                i += 7;
            }
        }

        Assert.Empty(suspeitos);
    }
    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
