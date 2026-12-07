namespace FugaTES.Aplicacao.Configuracao;

/// <summary>Um canal da API privada de leitura: o ambiente, a frase de aprovação e a porta.</summary>
public sealed record LeituraPrivadaIngresso(string Ambiente, string Aprovacao, int PortaRemota);

/// <summary>
/// OS CANAIS DA API PRIVADA DE LEITURA, NUM LUGAR SÓ.
///
/// Os três campos valem JUNTOS: a porta é a identidade do canal — é por ela que o túnel do desktop
/// chega — e a frase de aprovação é o que o operador declara. Aceitar a frase do DEV numa porta de
/// QAS seria servir dados de um ambiente por um canal autorizado para outro.
///
/// POR QUE AQUI, E NÃO EM CADA LADO. Esta decisão vive em três binários diferentes: o receptor
/// (que serve), o túnel do desktop (que chega) e a sessão unificada (que valida o perfil antes de
/// abrir o túnel). Em 06/11/2026 eu converti dois, escrevi em comentário que eram "duas listas, a
/// mesma decisão em dois lugares" — e eram três. O terceiro exigia 18762 e recusou o QAS120 com
/// "Binding SSH de leitura ausente ou inválido", uma mensagem que não aponta para porta nenhuma.
///
/// Contar de cabeça quantos lugares repetem uma regra é o mesmo erro de enumerar de memória as
/// diretivas de uma unidade: parece derivação e é lembrança. Com a lista aqui, acrescentar um
/// ambiente é um lugar só, e quem não a usar aparece numa busca.
///
/// A PORTA LOCAL DO TÚNEL (18761) NÃO ENTRA NESTA LISTA. Ela é a ponta de cá, fixa por desenho —
/// o túnel sempre encaminha 127.0.0.1:18761 para a porta remota do ambiente.
/// </summary>
public static class LeituraPrivadaIngressos
{
    /// <summary>A ponta LOCAL do túnel, igual para todos os ambientes.</summary>
    public const int PortaLocal = 18761;

    public static readonly LeituraPrivadaIngresso Dev110 =
        new("DEV110", "FUGATES-UNIFIED-POSTGRESQL-DEV", 18762);

    /// <summary>
    /// QAS120. A porta é 18764 e não 18763: aquela é do serviço fugates-acm-manual-retry, o que
    /// só o inventário da VM mostrou — a primeira escolha colidia com um serviço em uso.
    /// </summary>
    public static readonly LeituraPrivadaIngresso Qas120 =
        new("QAS120", "FUGATES-UNIFIED-POSTGRESQL-QAS120", 18764);

    /// <summary>
    /// QAS130. A porta remota é 18765, a seguinte livre: 18763 é do fugates-acm-manual-retry e
    /// 18764 é do QAS120. O operador aprovou 18765 em 09/11/2026.
    ///
    /// A frase é o que o perfil do QAS130 tem de declarar, exatamente assim — a lista diz qual
    /// frase vale para qual ambiente, e o operador a escreve no perfil. Declarar a frase do
    /// QAS120 num processo do QAS130 não abre canal nenhum, que é o ponto do par.
    /// </summary>
    public static readonly LeituraPrivadaIngresso Qas130 =
        new("QAS130", "FUGATES-UNIFIED-POSTGRESQL-QAS130", 18765);

    /// <summary>
    /// QAS110. A porta remota é 18768, a seguinte livre: 18763 é do fugates-acm-manual-retry do
    /// DEV110, 18764 e 18765 são as leituras do QAS120 e do QAS130, e 18766 e 18767 são os
    /// serviços de comando daqueles dois (ver <see cref="ComandoRetryIngressos"/>). O operador
    /// aprovou 18768 em 26/11/2026.
    ///
    /// A frase é o que o perfil do QAS110 tem de declarar, exatamente assim.
    /// </summary>
    public static readonly LeituraPrivadaIngresso Qas110 =
        new("QAS110", "FUGATES-UNIFIED-POSTGRESQL-QAS110", 18768);

    public static readonly LeituraPrivadaIngresso Prd =
        new("PRD", "FUGATES-UNIFIED-POSTGRESQL-PRD", 18770);

    public static readonly LeituraPrivadaIngresso[] Aprovados = [Dev110, Qas120, Qas130, Qas110, Prd];

    /// <summary>O canal deste par, ou nulo quando a frase não é a daquele ambiente.</summary>
    public static LeituraPrivadaIngresso? Por(string? ambiente, string? aprovacao)
        => Array.Find(Aprovados, i => i.Ambiente == ambiente && i.Aprovacao == aprovacao);

    /// <summary>O canal daquele ambiente, sem olhar a frase. Para quem só precisa da porta.</summary>
    public static LeituraPrivadaIngresso? PorAmbiente(string? ambiente)
        => Array.Find(Aprovados, i => i.Ambiente == ambiente);

    /// <summary>
    /// O AMBIENTE DE UMA INSTALAÇÃO DO DESKTOP, pela frase de aprovação que o perfil dela declara.
    ///
    /// POR QUE ISTO EXISTE. O perfil de comandos do desktop (FugaTES.retry-command.json) declara
    /// uma porta remota, e nada nele diz a qual ambiente aquela instalação pertence. Em
    /// 10/11/2026 o perfil do QAS120 foi encontrado como CÓPIA BYTE A BYTE do do DEV110 — mesma
    /// porta 18763, mesmo arquivo de credencial do DEV110 —, então o botão "Reenviar" do QAS120
    /// abria túnel para o serviço do DEV110 e perguntava a ele sobre uma integração do QAS120.
    /// O que impediu o estrago foi aquela integração não estar na lista de aprovações do DEV: com
    /// ela lá, o reenvio teria executado contra o BANCO DO DEV110.
    ///
    /// A frase de aprovação é o que a instalação declara sobre si mesma e já é conferida contra o
    /// canal de leitura. Então ela — e não o que o perfil de comandos disser — é a resposta à
    /// pergunta "de que ambiente é este desktop".
    /// </summary>
    public static LeituraPrivadaIngresso? PorAprovacao(string? aprovacao)
        => string.IsNullOrWhiteSpace(aprovacao) ? null
            : Array.Find(Aprovados, i => i.Aprovacao == aprovacao.Trim());

    /// <summary>
    /// Esta porta remota é de algum canal aprovado? Pergunta mais fraca do que <see cref="Por"/>,
    /// e serve a quem vê a porta sem saber o ambiente — o construtor de argumentos do túnel.
    /// </summary>
    public static bool EhPortaRemotaAprovada(int porta)
        => porta == PortaLocal || Array.Exists(Aprovados, i => i.PortaRemota == porta);
}
