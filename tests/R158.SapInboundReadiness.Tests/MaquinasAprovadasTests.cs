using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// Em que maquina cada ambiente roda, e a diferenca entre a pergunta forte e a fraca.
/// </summary>
/// <remarks>
/// <para>
/// POR QUE ESTA TABELA EXISTE: em 07/12/2026 foi criado o ambiente de producao em OUTRA maquina
/// (vmfugatesprodfbc, 192.168.17.237). Ate ali os quatro ambientes dividiam uma VM so, e o nome
/// dela estava escrito como literal em nove arquivos de guarda. Com duas maquinas, "e uma das
/// nossas" deixa de ser a mesma pergunta que "e a maquina DESTE ambiente".
/// </para>
/// <para>
/// O QUE ESTES TESTES PROTEGEM, e e o erro facil de cometer na proxima mudanca: trocar a pergunta
/// forte pela fraca. As duas passam no caminho feliz - hoje todos os ambientes estao na mesma
/// maquina, entao QUALQUER das duas aceita tudo o que e valido. A diferenca so aparece quando ha
/// duas maquinas, e e justamente ali que ela importa: um processo de QAS rodando na maquina de
/// producao alcanca o SAP produtivo. Por isso ha teste cobrando que a forte RECUSE o cruzado, com
/// uma maquina de mentira acrescentada a tabela de proposito.
/// </para>
/// </remarks>
public sealed class MaquinasAprovadasTests
{
    /// <summary>Sem ambiente na tabela, os testes abaixo passariam sem provar nada.</summary>
    [Fact]
    public void Todo_ambiente_aprovado_tem_maquina()
    {
        var semMaquina = AmbientesBanco.Aprovados
            .Where(a => MaquinasAprovadas.PorAmbiente(a) is null)
            .Select(a => a.Nome)
            .ToArray();

        Assert.True(semMaquina.Length == 0,
            "Ambiente aprovado sem maquina na tabela — " + string.Join(", ", semMaquina)
            + ". Um guarda que peca a maquina deste ambiente recusaria a partida do servico.");
    }

    /// <summary>
    /// O ESTADO DE HOJE, fixado de proposito: os quatro ambientes dividem a VM de homologacao.
    /// Quando o ambiente de producao entrar, este teste nao muda - ele fala dos quatro, e nao de
    /// "todos" -, e e isso que faz o teste seguinte ter sentido.
    /// </summary>
    [Theory]
    [InlineData("DEV110")]
    [InlineData("QAS120")]
    [InlineData("QAS130")]
    [InlineData("QAS110")]
    public void Os_quatro_de_homologacao_dividem_a_mesma_maquina(string ambiente)
    {
        var maquina = MaquinasAprovadas.Exigir(ambiente);

        Assert.Equal(MaquinasAprovadas.HostHomologacao, maquina.Host);
        Assert.Equal(MaquinasAprovadas.IpHomologacao, maquina.Ip);
    }

    /// <summary>O host do sistema operacional chega em qualquer caixa; isso nao e motivo de recusa.</summary>
    [Theory]
    [InlineData("vm-fugatesbio")]
    [InlineData("VM-FUGATESBIO")]
    [InlineData("Vm-FugatesBio")]
    [InlineData("  vm-fugatesbio  ")]
    public void A_caixa_e_o_espaco_do_hostname_nao_recusam(string host)
    {
        Assert.True(MaquinasAprovadas.EhMaquinaDe("QAS130", host));
        Assert.True(MaquinasAprovadas.EhHostAprovado(host));
    }

    [Theory]
    [InlineData("outra-maquina")]
    [InlineData("vm-fugatesbio2")]
    [InlineData("")]
    [InlineData(null)]
    public void Maquina_de_fora_e_recusada_pelas_duas_perguntas(string? host)
    {
        Assert.False(MaquinasAprovadas.EhMaquinaDe("QAS130", host));
        Assert.False(MaquinasAprovadas.EhHostAprovado(host));
    }

    /// <summary>Ambiente que nao esta na tabela nao tem maquina — e nao herda a de ninguem.</summary>
    [Theory]
    [InlineData("QAS140")]
    [InlineData("PRODUCAO")]
    [InlineData("")]
    [InlineData(null)]
    public void Ambiente_de_fora_nao_tem_maquina(string? ambiente)
    {
        Assert.Null(MaquinasAprovadas.PorAmbiente(ambiente));
        Assert.False(MaquinasAprovadas.EhMaquinaDe(ambiente, MaquinasAprovadas.HostHomologacao));
        Assert.Throws<InvalidOperationException>(() => MaquinasAprovadas.Exigir(ambiente));
    }

    // --- a diferenca entre as duas perguntas ---------------------------------------------------

    /// <summary>
    /// O TESTE QUE JUSTIFICA A TABELA. Com DUAS maquinas, a pergunta forte recusa o cruzado e a
    /// fraca nao. Hoje nenhum ambiente real exercita isso - todos dividem maquina -, entao o par
    /// de mentira abaixo e a unica forma de cobrar a propriedade antes de producao existir.
    /// </summary>
    [Fact]
    public void Com_duas_maquinas_a_pergunta_forte_recusa_o_cruzado()
    {
        MaquinaDoAmbiente[] duas =
        [
            new("HML", "maquina-de-hml", "10.0.0.1"),
            new("PRODUCAO", "maquina-de-producao", "10.0.0.2"),
        ];

        // a forte: so o par passa
        Assert.True(EhMaquinaDe(duas, "HML", "maquina-de-hml"));
        Assert.True(EhMaquinaDe(duas, "PRODUCAO", "maquina-de-producao"));
        Assert.False(EhMaquinaDe(duas, "HML", "maquina-de-producao"));
        Assert.False(EhMaquinaDe(duas, "PRODUCAO", "maquina-de-hml"));

        // a fraca: as duas maquinas passam para qualquer ambiente - e por isso ela nao serve
        // onde o ambiente e conhecido
        Assert.True(EhHostAprovado(duas, "maquina-de-hml"));
        Assert.True(EhHostAprovado(duas, "maquina-de-producao"));
    }

    // As duas perguntas, reescritas sobre uma tabela dada: mesma regra de comparacao da
    // MaquinasAprovadas (caixa ignorada no host, ambiente pela tabela), aplicada a um par de
    // mentira. Reescrever e o preco de nao abrir a tabela real para teste - e abri-la permitiria
    // que um teste futuro acrescentasse ambiente, que e pior.
    private static bool EhMaquinaDe(MaquinaDoAmbiente[] tabela, string? ambiente, string? host)
    {
        var h = host?.Trim();
        return !string.IsNullOrEmpty(h)
            && Array.Find(tabela, m => string.Equals(m.Ambiente, ambiente?.Trim(), StringComparison.OrdinalIgnoreCase)) is { } m2
            && string.Equals(m2.Host, h, StringComparison.OrdinalIgnoreCase);
    }

    private static bool EhHostAprovado(MaquinaDoAmbiente[] tabela, string? host)
    {
        var h = host?.Trim();
        return !string.IsNullOrEmpty(h)
            && Array.Exists(tabela, m => string.Equals(m.Host, h, StringComparison.OrdinalIgnoreCase));
    }

    // --- o endereco ----------------------------------------------------------------------------

    /// <summary>
    /// COM AS DUAS MAQUINAS REAIS, e a diferenca deixa de precisar de par de mentira: o endereco
    /// de producao E aprovado (a pergunta fraca passa) e NAO e o do QAS130 (a forte recusa). Este
    /// teste dizia "o .237 nao e aprovado" ate 07/12/2026, quando a maquina de producao entrou na
    /// tabela - e e justamente essa entrada que da sentido ao par de perguntas.
    /// </summary>
    [Fact]
    public void O_endereco_da_maquina_tambem_tem_as_duas_perguntas()
    {
        Assert.True(MaquinasAprovadas.EhIpAprovado(MaquinasAprovadas.IpHomologacao));
        Assert.True(MaquinasAprovadas.EhIpDe("QAS130", MaquinasAprovadas.IpHomologacao));

        // o de producao e aprovado, e nao e o deste ambiente
        Assert.True(MaquinasAprovadas.EhIpAprovado("192.168.17.237"));
        Assert.False(MaquinasAprovadas.EhIpDe("QAS130", "192.168.17.237"));
        Assert.True(MaquinasAprovadas.EhIpDe("PRD", "192.168.17.237"));
        Assert.False(MaquinasAprovadas.EhIpDe("PRD", MaquinasAprovadas.IpHomologacao));

        // e um endereco de fora continua recusado pelas duas
        Assert.False(MaquinasAprovadas.EhIpAprovado("192.168.17.99"));
        Assert.False(MaquinasAprovadas.EhIpDe("PRD", "192.168.17.99"));
    }

    /// <summary>
    /// O endereco e comparado BYTE A BYTE, sem normalizar. "192.168.017.040" e o mesmo host para a
    /// pilha de rede, mas aceita-lo aqui abriria a porta para a forma octal, que o navegador e o
    /// curl leem como OUTRO endereco. Guarda de endereco compara texto.
    /// </summary>
    [Theory]
    [InlineData("192.168.017.040")]
    [InlineData("192.168.17.40 ")]
    [InlineData("::ffff:192.168.17.40")]
    public void O_endereco_nao_e_normalizado(string ip)
        => Assert.Equal(ip.Trim() == MaquinasAprovadas.IpHomologacao, MaquinasAprovadas.EhIpAprovado(ip));
}
