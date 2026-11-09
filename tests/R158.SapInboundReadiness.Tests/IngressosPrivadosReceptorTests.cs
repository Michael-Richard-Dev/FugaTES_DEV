using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O PAR (ROTULO, PORTA) DOS RECEPTORES, e a prova de que a porta existe UMA VEZ.
///
/// Antes de 09/11/2026 a porta 18087 do QAS120 estava escrita tres vezes: na lista do
/// ToledoCallbackAdmission, na conferencia do perfil dentro do SapCorporatePrivateIngress e, de
/// novo, na conferencia da conexao do mesmo arquivo. Acrescentar o QAS130 por copia faria seis.
///
/// Esta classe guarda as duas propriedades que isso compra: o par continua indivisivel, e o
/// numero continua num lugar so - a ultima e conferida LENDO O CODIGO DE PRODUCAO, porque uma
/// segunda copia nao da erro de compilacao nem falha teste nenhum; ela so discorda um dia.
/// </summary>
public sealed class IngressosPrivadosReceptorTests
{
    [Fact]
    public void Os_tres_receptores_sao_aprovados()
    {
        Assert.Equal("DEV110", IngressosPrivadosReceptor.Por("DEV", 18086)!.Ambiente.Nome);
        Assert.Equal("QAS120", IngressosPrivadosReceptor.Por("QAS120", 18087)!.Ambiente.Nome);
        Assert.Equal("QAS130", IngressosPrivadosReceptor.Por("QAS130", 18088)!.Ambiente.Nome);
    }

    /// <summary>
    /// O PAR E INDIVISIVEL: rotulo de um receptor com a porta de outro nao e ingresso nenhum.
    /// Admitir isso deixaria trafego de um ambiente entrar por um canal autorizado para o outro.
    /// </summary>
    [Theory]
    [InlineData("DEV", 18087)]
    [InlineData("DEV", 18088)]
    [InlineData("QAS120", 18086)]
    [InlineData("QAS120", 18088)]
    [InlineData("QAS130", 18086)]
    [InlineData("QAS130", 18087)]
    [InlineData("DEV110", 18086)]   // o rotulo do DEV e "DEV", nao o nome do ambiente
    [InlineData("QAS", 18087)]
    [InlineData("", 18087)]
    [InlineData(null, 18087)]
    [InlineData("QAS130", 0)]
    public void Rotulo_de_um_com_porta_de_outro_nao_passa(string? rotulo, int porta)
        => Assert.Null(IngressosPrivadosReceptor.Por(rotulo, porta));

    /// <summary>
    /// O ROTULO DO DEV NAO E O NOME DO AMBIENTE, e isso e herdado. O receptor do DEV110 declara
    /// Environment="DEV" no perfil, de quando havia um ambiente so; os dois QAS declaram o proprio
    /// nome. Esta assimetria esta fixada aqui para ninguem a "corrigir" e derrubar o receptor que
    /// esta em producao.
    /// </summary>
    [Fact]
    public void A_assimetria_do_rotulo_do_DEV_e_deliberada()
    {
        Assert.Equal("DEV", IngressosPrivadosReceptor.Dev110.Rotulo);
        Assert.Equal("DEV110", IngressosPrivadosReceptor.Dev110.Ambiente.Nome);
        Assert.NotEqual(IngressosPrivadosReceptor.Dev110.Rotulo, IngressosPrivadosReceptor.Dev110.Ambiente.Nome);
        // Nos dois QAS eles coincidem, e e por isso que o par de la pode ser achado pelo nome.
        Assert.Equal(IngressosPrivadosReceptor.Qas120.Ambiente.Nome, IngressosPrivadosReceptor.Qas120.Rotulo);
        Assert.Equal(IngressosPrivadosReceptor.Qas130.Ambiente.Nome, IngressosPrivadosReceptor.Qas130.Rotulo);
    }

    [Fact]
    public void Nao_ha_rotulo_porta_nem_ambiente_repetido()
    {
        var lista = IngressosPrivadosReceptor.Aprovados;
        Assert.Equal(lista.Length, lista.Select(i => i.Rotulo).Distinct(StringComparer.Ordinal).Count());
        Assert.Equal(lista.Length, lista.Select(i => i.Porta).Distinct().Count());
        Assert.Equal(lista.Length, lista.Select(i => i.Ambiente.Nome).Distinct(StringComparer.Ordinal).Count());
        // Todo ingresso pertence a um ambiente que a outra lista aprova - as duas se cobrem.
        Assert.All(lista, i => Assert.Contains(i.Ambiente, AmbientesBanco.Aprovados));
    }

    [Fact]
    public void A_porta_vem_do_ambiente_sem_ninguem_escrever_o_numero()
    {
        Assert.Equal(18087, IngressosPrivadosReceptor.PorAmbiente(AmbientesBanco.Qas120)!.Porta);
        Assert.Equal(18088, IngressosPrivadosReceptor.PorAmbiente(AmbientesBanco.Qas130)!.Porta);
        Assert.Null(IngressosPrivadosReceptor.PorAmbiente(null));
    }

    /// <summary>
    /// A PORTA DO QAS NAO ESTA ESCRITA EM MAIS NENHUM LUGAR DO CODIGO DE PRODUCAO.
    ///
    /// Esta e a unica conferencia desta classe que nao e sobre comportamento: uma segunda copia do
    /// numero compila, passa em todo teste e so discorda no dia em que alguem mudar uma das duas.
    /// Foi assim que a porta chegou a tres copias. A busca e no diretorio src inteiro, e nao nos
    /// dois arquivos que eu lembro de ter corrigido - lembrar quais sao os lugares foi exatamente
    /// o erro que levou a LeituraPrivadaIngressos a nascer: eram tres, e eu contei dois.
    ///
    /// COMENTARIO TAMBEM CONTA, e isso e deliberado. A primeira corrida deste teste reprovou por
    /// um comentario que eu havia escrito no ToledoCallbackAdmission citando o numero. Nao e falso
    /// positivo: um numero em prosa envelhece igual a um literal, e passa a AFIRMAR o que nao e
    /// mais verdade - com a autoridade de quem explica. Quem precisa do numero le a lista.
    /// </summary>
    [Theory]
    [InlineData("18087")]
    [InlineData("18088")]
    public void A_porta_do_QAS_aparece_num_arquivo_so(string porta)
    {
        var src = Path.Combine(RaizDoRepositorio(), "src");
        Assert.True(Directory.Exists(src), $"nao achei o diretorio src: {src}");

        var arquivos = Directory.EnumerateFiles(src, "*.cs", SearchOption.AllDirectories)
            .Where(a => File.ReadAllText(a).Contains(porta, StringComparison.Ordinal))
            .Select(a => Path.GetFileName(a))
            .OrderBy(a => a, StringComparer.Ordinal)
            .ToArray();

        Assert.Equal(["IngressosPrivadosReceptor.cs"], arquivos);
    }

    /// <summary>
    /// A PORTA DO DEV (18086) E A EXCECAO CONHECIDA, e esta dita para nao parecer descuido.
    ///
    /// Ela aparece tambem como valor PADRAO de ToledoCallbackAdmissionOptions.PrivateListenerPort,
    /// de quando havia um ambiente so. Isso e uma segunda copia de verdade, e eu NAO a removi: o
    /// padrao e o que o receptor do DEV110 usa hoje em producao, e troca-lo e mexer no que esta no
    /// ar para ganhar simetria. Fica registrada aqui, com o numero de arquivos esperado, para que
    /// uma TERCEIRA copia reprove.
    /// </summary>
    [Fact]
    public void A_porta_do_DEV_tem_a_segunda_copia_conhecida_e_so_ela()
    {
        var src = Path.Combine(RaizDoRepositorio(), "src");

        var arquivos = Directory.EnumerateFiles(src, "*.cs", SearchOption.AllDirectories)
            .Where(a => File.ReadAllText(a).Contains("18086", StringComparison.Ordinal))
            .Select(Path.GetFileName)
            .OrderBy(a => a, StringComparer.Ordinal)
            .ToArray();

        Assert.Equal(["IngressosPrivadosReceptor.cs", "ToledoCallbackAdmission.cs"], arquivos);
    }

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
