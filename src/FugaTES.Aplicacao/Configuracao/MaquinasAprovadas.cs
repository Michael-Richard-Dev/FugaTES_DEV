namespace FugaTES.Aplicacao.Configuracao;

/// <summary>A maquina de um ambiente: o nome do host e o endereco dele na rede interna.</summary>
public sealed record MaquinaDoAmbiente(string Ambiente, string Host, string Ip);

/// <summary>
/// Em que maquina cada ambiente roda.
///
/// ATE 07/12/2026 ISTO NAO ERA UMA TABELA: era o literal "vm-fugatesbio" escrito em nove arquivos
/// de guarda, mais o "192.168.17.40" escrito em outros tantos. Nao era descuido - era o que
/// impedia o motor do MM, o coletor de emissores e o catalogo de transportadoras de subirem numa
/// maquina que ninguem aprovou, e de o desktop abrir tunel para um host qualquer. O mesmo
/// raciocinio do <see cref="AmbientesSap"/>: a lista preserva a propriedade, e o que muda e que
/// agora ha nomes nela em vez de um literal repetido.
///
/// O QUE FORCOU A TABELA foi o ambiente de producao, criado em 07/12/2026 em OUTRA maquina -
/// vmfugatesprodfbc, 192.168.17.237. Ate aqui todos os quatro ambientes dividiam uma VM so, e por
/// isso "a maquina certa" e "a maquina" eram a mesma frase. Com duas maquinas elas se separam, e
/// um guarda que diga apenas "e uma das nossas" aceitaria um processo de QAS rodando na maquina de
/// producao - que e exatamente o que nao pode passar, porque la ele alcanca o SAP produtivo.
///
/// POR ISSO HA DUAS PERGUNTAS, E NAO UMA. <see cref="EhMaquinaDe"/> e a forte: recebe o ambiente e
/// o host, e so aceita o par. <see cref="EhHostAprovado"/> e a fraca, e serve ao mesmo caso que o
/// <see cref="AmbientesSap.EhOrigemAprovada"/> serve - guarda que ve o endereco e nao o perfil,
/// cuja pergunta e "este host e uma maquina nossa?". Usar a fraca onde cabe a forte aceita o
/// ambiente de uma maquina na outra, e foi para nao perder essa diferenca que as duas estao aqui
/// lado a lado, com este paragrafo entre elas.
///
/// NAO HA CHAVE DE CONFIGURACAO dizendo "este processo roda na maquina tal", pelo mesmo motivo que
/// nao ha uma dizendo o ambiente: seria uma terceira fonte de verdade capaz de discordar das
/// outras duas. Quem responde onde o processo esta e o sistema operacional
/// (<c>Environment.MachineName</c>), e quem responde de que ambiente ele e sao os pares que ele
/// tem configurados - SAP e banco. Esta tabela so diz se os dois combinam.
/// </summary>
public static class MaquinasAprovadas
{
    /// <summary>
    /// A VM de homologacao, que atende QUATRO ambientes. Nao e um acidente de historia que valha
    /// corrigir: DEV110, QAS120, QAS130 e QAS110 compartilham maquina de proposito, e o que os
    /// separa ali e o par (banco, papel) de cada um, mais a porta propria de cada ingresso.
    /// </summary>
    public const string HostHomologacao = "vm-fugatesbio";

    /// <summary>O endereco da VM de homologacao na rede interna.</summary>
    public const string IpHomologacao = "192.168.17.40";

    public static readonly MaquinaDoAmbiente Dev110 = new("DEV110", HostHomologacao, IpHomologacao);
    public static readonly MaquinaDoAmbiente Qas120 = new("QAS120", HostHomologacao, IpHomologacao);
    public static readonly MaquinaDoAmbiente Qas130 = new("QAS130", HostHomologacao, IpHomologacao);
    public static readonly MaquinaDoAmbiente Qas110 = new("QAS110", HostHomologacao, IpHomologacao);

    /// <summary>
    /// A maquina de producao, e a razao de esta tabela existir. O nome do host foi lido do
    /// proprio shell dela em 07/12/2026 ("vmfugatesprodfbc"), e nao derivado do padrao dos outros
    /// - se estiver errado, o servico recusa a partida com MM_VM_HOST_REJECTED, que e o modo certo
    /// de errar isto.
    /// </summary>
    public static readonly MaquinaDoAmbiente Prd = new("PRD", "vmfugatesprodfbc", "192.168.17.237");

    public static readonly MaquinaDoAmbiente[] Aprovadas = [Dev110, Qas120, Qas130, Qas110, Prd];

    /// <summary>A maquina deste ambiente, ou nula quando o ambiente nao esta na tabela.</summary>
    public static MaquinaDoAmbiente? PorAmbiente(string? ambiente)
        => ambiente is null ? null : Array.Find(Aprovadas,
            m => string.Equals(m.Ambiente, ambiente.Trim(), StringComparison.OrdinalIgnoreCase));

    /// <summary>A maquina deste ambiente, pelo par de banco dele.</summary>
    public static MaquinaDoAmbiente? PorAmbiente(AmbienteBanco? ambiente)
        => PorAmbiente(ambiente?.Nome);

    /// <summary>
    /// A PERGUNTA FORTE: este host e a maquina DESTE ambiente?
    ///
    /// O host vem do sistema operacional e a comparacao ignora caixa, porque
    /// <c>Environment.MachineName</c> no Linux devolve o hostname como o kernel o tem, e um
    /// hostname em maiusculas num arquivo de rede nao e motivo para recusar a partida de um
    /// servico. O nome do ambiente, esse, e comparado pela tabela - nao por igualdade de texto.
    /// </summary>
    public static bool EhMaquinaDe(string? ambiente, string? host)
    {
        var h = host?.Trim();
        return !string.IsNullOrEmpty(h) && PorAmbiente(ambiente) is { } maquina
            && string.Equals(maquina.Host, h, StringComparison.OrdinalIgnoreCase);
    }

    /// <inheritdoc cref="EhMaquinaDe(string?,string?)"/>
    public static bool EhMaquinaDe(AmbienteBanco? ambiente, string? host)
        => EhMaquinaDe(ambiente?.Nome, host);

    /// <inheritdoc cref="EhMaquinaDe(string?,string?)"/>
    public static bool EhMaquinaDe(AmbienteSap? ambiente, string? host)
        => EhMaquinaDe(ambiente?.Nome, host);

    /// <summary>
    /// A PERGUNTA FRACA: este host e alguma maquina nossa?
    ///
    /// E MAIS FRACA do que <see cref="EhMaquinaDe(string?,string?)"/> e serve a um caso so, igual
    /// ao do <see cref="AmbientesSap.EhOrigemAprovada"/>: quem ve o endereco e nao tem o ambiente
    /// em maos. Quem tem o ambiente usa a forte - esta aceitaria um processo de homologacao
    /// rodando na maquina de producao.
    /// </summary>
    public static bool EhHostAprovado(string? host)
    {
        var h = host?.Trim();
        return !string.IsNullOrEmpty(h)
            && Array.Exists(Aprovadas, m => string.Equals(m.Host, h, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>Se este endereco e o de alguma maquina nossa. Mesma forca da pergunta fraca.</summary>
    public static bool EhIpAprovado(string? ip)
    {
        var e = ip?.Trim();
        return !string.IsNullOrEmpty(e)
            && Array.Exists(Aprovadas, m => string.Equals(m.Ip, e, StringComparison.Ordinal));
    }

    /// <summary>
    /// Se este endereco e o da maquina DESTE ambiente. A forma forte do <see cref="EhIpAprovado"/>,
    /// para o tunel do desktop, que sabe para que ambiente esta abrindo.
    /// </summary>
    public static bool EhIpDe(string? ambiente, string? ip)
    {
        var e = ip?.Trim();
        return !string.IsNullOrEmpty(e) && PorAmbiente(ambiente) is { } maquina
            && string.Equals(maquina.Ip, e, StringComparison.Ordinal);
    }

    /// <summary>
    /// A maquina deste ambiente, ou excecao nomeando o que falta. Para quem ja decidiu que vai
    /// parar se o ambiente nao estiver na tabela, e nao quer escrever o <c>null</c> a mao.
    /// </summary>
    public static MaquinaDoAmbiente Exigir(string? ambiente)
        => PorAmbiente(ambiente) ?? throw new InvalidOperationException("MAQUINA_DO_AMBIENTE_NAO_APROVADA");
}
