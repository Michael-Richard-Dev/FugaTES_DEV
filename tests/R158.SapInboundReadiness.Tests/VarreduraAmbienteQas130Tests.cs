using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A VARREDURA DO AMBIENTE NOVO: nenhum lugar do codigo cita um QAS sem citar o outro.
///
/// QUAL DEFEITO ISTO PEGA. Acrescentar um ambiente nao e uma edicao: sao NOVE lugares, cada um
/// decidindo "quais ambientes este fluxo aceita". Em 09/11/2026 eu converti oito e a varredura
/// achou o nono - o MmRetryPolicyFile, que mapeia ambiente para caminho de arquivo e teria feito
/// o motor de MM do QAS130 recusar a propria politica. Nenhum teste reprovava por isso, porque
/// aqueles oito sitios nao tinham guarda de contagem: ampliar nao quebrava nada, e ESQUECER de
/// ampliar tambem nao.
///
/// POR QUE A FORMA E "CITA UM, CITA O OUTRO", e nao um teste por sitio. Um teste por sitio
/// precisaria eu ENUMERAR os sitios - e enumerar de memoria quantos lugares repetem uma regra foi
/// exatamente o erro que criou a LeituraPrivadaIngressos (eram tres, contei dois) e o que deixou
/// o IdTransportadora passar duas vezes (a regra vivia em duas copias, corrigi uma). Esta forma
/// nao depende de eu saber a lista: ela PERGUNTA ao diretorio src.
///
/// QUANDO ELA REPROVAR DE FORMA LEGITIMA: um fluxo que o operador decidiu NAO ampliar - por
/// exemplo um que fique restrito ao QAS120 de proposito. Nesse dia a excecao entra em
/// <see cref="RestritosAoQas120"/>, com o motivo escrito. A lista existe vazia para que a
/// primeira excecao seja uma decisao, e nao uma edicao no teste.
/// </summary>
public sealed class VarreduraAmbienteQas130Tests
{
    /// <summary>
    /// Arquivos que citam o QAS120 e NAO devem citar o QAS130, com o motivo. Vazia em
    /// 09/11/2026: nenhum fluxo ficou deliberadamente de fora.
    /// </summary>
    public static readonly (string Arquivo, string Motivo)[] RestritosAoQas120 = [];

    [Fact]
    public void Nenhum_arquivo_cita_um_QAS_sem_citar_o_outro()
    {
        var src = Path.Combine(RaizDoRepositorio(), "src");
        Assert.True(Directory.Exists(src), $"nao achei o diretorio src: {src}");

        var faltando = Directory.EnumerateFiles(src, "*.cs", SearchOption.AllDirectories)
            .Select(caminho => (Nome: Path.GetFileName(caminho), Texto: File.ReadAllText(caminho)))
            .Where(a => a.Texto.Contains("AmbientesBanco.Qas120", StringComparison.Ordinal)
                     || a.Texto.Contains("AmbientesSap.Qas120", StringComparison.Ordinal))
            .Where(a => !a.Texto.Contains("Qas130", StringComparison.Ordinal))
            .Select(a => a.Nome)
            .Except(RestritosAoQas120.Select(r => r.Arquivo), StringComparer.Ordinal)
            .OrderBy(a => a, StringComparer.Ordinal)
            .ToArray();

        Assert.Empty(faltando);
    }

    /// <summary>
    /// A excecao, quando existir, tem de vir com MOTIVO escrito - senao a lista vira o lugar onde
    /// se faz o teste passar.
    /// </summary>
    [Fact]
    public void Toda_excecao_tem_motivo()
        => Assert.All(RestritosAoQas120, r =>
        {
            Assert.False(string.IsNullOrWhiteSpace(r.Arquivo));
            Assert.True(r.Motivo?.Length > 20, "o motivo precisa explicar, nao rotular");
        });

    /// <summary>
    /// O ROTULO DO DEV CONCORDA ENTRE AS DUAS LISTAS QUE O REPETEM.
    ///
    /// O ToledoSapReturnAmbiente carrega o mesmo par (rotulo declarado, ambiente) do
    /// <see cref="IngressosPrivadosReceptor"/>, com a mesma assimetria: o DEV110 declara "DEV".
    /// As duas NAO foram fundidas de proposito - uma diz "este ambiente tem receptor", a outra
    /// "este ambiente pode enviar Toledo-&gt;SAP", e sao decisoes diferentes. O que nao pode e as
    /// duas discordarem sobre como o DEV se declara, e e isso que esta amarrado aqui.
    ///
    /// O tipo e internal e os testes nao alcancam internos deste assembly, entao a conferencia e
    /// feita no TEXTO do arquivo - que e o mesmo lugar onde a divergencia apareceria.
    /// </summary>
    [Fact]
    public void As_duas_listas_declaram_o_DEV_do_mesmo_jeito()
    {
        var arquivo = Path.Combine(RaizDoRepositorio(), "src", "FugaTES.Callback.Http", "ToledoSapReturnComposition.cs");
        Assert.True(File.Exists(arquivo), $"nao achei {arquivo}");
        var texto = File.ReadAllText(arquivo);

        var dev = IngressosPrivadosReceptor.Dev110;
        Assert.Contains($"new(\"{dev.Rotulo}\", \"{dev.Ambiente.Nome}\")", texto, StringComparison.Ordinal);
        // E os dois QAS, onde rotulo e nome coincidem.
        foreach (var i in new[] { IngressosPrivadosReceptor.Qas120, IngressosPrivadosReceptor.Qas130 })
            Assert.Contains($"new(\"{i.Rotulo}\", \"{i.Ambiente.Nome}\")", texto, StringComparison.Ordinal);
    }

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
