using FugaTES.Aplicacao.Configuracao;
using FugaTES.HostIntegracao.Mm;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// OS CAMINHOS DO MM SAO DO AMBIENTE, E CADA AMBIENTE TEM OS SEUS.
///
/// O QUE ESTA CLASSE IMPEDE. Ate 09/11/2026 o Program.cs escolhia o JSON de runtime do MM com um
/// TERNARIO: DEV110 lia /etc/fugates/mm/runtime.json e "qualquer outro" lia
/// /etc/fugates/qas120/mm-runtime.json. Com dois ambientes estava certo. Com o QAS130, o
/// "qualquer outro" passou a inclui-lo - e o motor do QAS130 leria banco, papel e diretorio de
/// estado do QAS120.
///
/// E SERIA SILENCIOSO: aquele AddJsonFile entra DEPOIS das variaveis de ambiente, e a ultima
/// fonte vence. A unidade do QAS130 declararia o banco certo em Environment= e gravaria no do
/// QAS120, com credencial valida e sem erro nenhum. O proprio comentario do Program.cs ja
/// descrevia essa armadilha - ela voltou pela porta do "senao".
///
/// O NOME DA UNIDADE E CONTRATO. O diretorio de credenciais e /run/credentials/&lt;unidade&gt;.service,
/// montado pelo systemd a partir do NOME da unidade: um nome diferente aqui faz o motor subir e
/// recusar a propria politica com MM_RETRY_RUNTIME_SCOPE_REJECTED - erro que fala de permissao e
/// nao do nome. Por isso os nomes estao fixados abaixo, e nao derivados por padrao.
/// </summary>
public sealed class CaminhosMmPorAmbienteTests
{
    public static TheoryData<string, string, string, string> Esperado() => new()
    {
        {
            "DEV110",
            "/run/credentials/fugates-mm-purchase-orders.service",
            "/home/michael/.fugates-mm/config/retry-policy.json",
            "/etc/fugates/mm/runtime.json"
        },
        {
            // SEM numero na unidade e no diretorio de estado: o QAS120 nasceu quando havia um
            // ambiente de qualidade so, e renomear hoje pararia servico que esta no ar.
            "QAS120",
            "/run/credentials/fugates-mm-qas-purchase-orders.service",
            "/home/michael/.fugates-mm-qas/config/retry-policy.json",
            "/etc/fugates/qas120/mm-runtime.json"
        },
        {
            "QAS130",
            "/run/credentials/fugates-mm-qas130-purchase-orders.service",
            "/home/michael/.fugates-mm-qas130/config/retry-policy.json",
            "/etc/fugates/qas130/mm-runtime.json"
        },
    };

    [Theory]
    [MemberData(nameof(Esperado))]
    public void Cada_ambiente_tem_os_seus_caminhos(string ambiente, string runtime, string politica, string config)
    {
        var a = AmbientesBanco.PorNome(ambiente)!;

        Assert.Equal(runtime, MmRetryPolicyFile.RuntimeDirectoryFor(a));
        Assert.Equal(politica, MmRetryPolicyFile.PolicyPathFor(a));
        Assert.Equal(config, MmRetryPolicyFile.ConfigPathFor(a));
    }

    /// <summary>
    /// NENHUM CAMINHO SE REPETE ENTRE AMBIENTES. Dois ambientes apontando para o mesmo arquivo
    /// seria o cruzamento pelo disco: um grava o que o outro le, os dois com permissao legitima.
    /// </summary>
    [Fact]
    public void Nenhum_caminho_e_compartilhado()
    {
        var caminhos = AmbientesBanco.Aprovados
            .SelectMany(a => new[]
            {
                MmRetryPolicyFile.RuntimeDirectoryFor(a),
                MmRetryPolicyFile.PolicyPathFor(a),
                MmRetryPolicyFile.ConfigPathFor(a)
            })
            .ToArray();

        Assert.Equal(caminhos.Length, caminhos.Distinct(StringComparer.Ordinal).Count());
    }

    /// <summary>
    /// O DIRETORIO DE CREDENCIAIS CORRESPONDE AO NOME DA UNIDADE, que e o contrato com o systemd.
    /// Esta e a conferencia que teria evitado o "fugates-mm-qas" que eu inventei antes de olhar o
    /// que o codigo esperava.
    /// </summary>
    [Theory]
    [InlineData("DEV110", "fugates-mm-purchase-orders")]
    [InlineData("QAS120", "fugates-mm-qas-purchase-orders")]
    [InlineData("QAS130", "fugates-mm-qas130-purchase-orders")]
    public void O_diretorio_de_credenciais_e_o_nome_da_unidade(string ambiente, string unidade)
        => Assert.Equal($"/run/credentials/{unidade}.service",
            MmRetryPolicyFile.RuntimeDirectoryFor(AmbientesBanco.PorNome(ambiente)!));

    /// <summary>
    /// AMBIENTE FORA DA TABELA RECUSA COM NOME, em vez de cair num padrao. Cair num padrao e
    /// exatamente o que o ternario fazia.
    /// </summary>
    [Fact]
    public void Ambiente_desconhecido_recusa_em_vez_de_escolher_um()
    {
        var estranho = new AmbienteBanco("QAS999", "fugates_qas999", "a", "b", "c", "d", "e", "f");

        Assert.Equal("MM_RETRY_ENVIRONMENT_REJECTED",
            Assert.Throws<InvalidOperationException>(() => MmRetryPolicyFile.ConfigPathFor(estranho)).Message);
    }

    /// <summary>
    /// E O Program.cs NAO ESCOLHE MAIS SOZINHO. Conferido no fonte: se voltar a haver um ternario
    /// com o caminho do QAS escrito ali, o "senao" volta a incluir todo ambiente novo.
    /// </summary>
    [Fact]
    public void O_Program_le_a_tabela_e_nao_decide_por_conta_propria()
    {
        var fonte = File.ReadAllText(Path.Combine(
            RaizDoRepositorio(), "src", "FugaTES.HostIntegracao", "Program.cs"));

        Assert.Contains("MmRetryPolicyFile.ConfigPathFor", fonte, StringComparison.Ordinal);
        Assert.DoesNotContain("qas120/mm-runtime.json", fonte, StringComparison.Ordinal);
    }

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
