namespace FugaTES.Aplicacao.Configuracao;

/// <summary>As unidades systemd de um ambiente, e os diretorios de credencial que elas implicam.</summary>
/// <param name="Ambiente">O mesmo nome de <see cref="AmbientesBanco"/> e <see cref="AmbientesSap"/>.</param>
public sealed record UnidadesDoAmbiente(string Ambiente, string Receptor, string MotorSd, string ComandoRetry)
{
    public string DiretorioReceptor => "/run/credentials/" + Receptor;
    public string DiretorioMotorSd => "/run/credentials/" + MotorSd;
}

/// <summary>
/// O NOME DA UNIDADE E CONTRATO COM O SYSTEMD, e esta e a UNICA lista dele.
///
/// O systemd monta as credenciais de LoadCredential em /run/credentials/&lt;nome da unidade&gt;. Quem
/// le uma credencial tem de conferir que o diretorio e o da PROPRIA unidade - e para isso precisa
/// conhecer os nomes aprovados.
///
/// POR QUE ESTA CLASSE EXISTE. Ate 09/11/2026 essa lista existia em DUAS COPIAS, uma dentro do
/// <c>CarrierSystemdCredentials</c> (receptores) e outra dentro do <c>MotorSdCredenciais</c>
/// (motores SD), cada uma com dois nomes escritos a mao. O QAS130 subiu com as duas desatualizadas
/// e o resultado foi o custo de sempre: o motor do QAS130 recusou a partida com
/// SD_MOTOR_CREDENCIAL_DIRETORIO_INVALIDO LENDO O DIRETORIO CERTO - o dele -, e o receptor teria
/// falhado em seguida pelo mesmo motivo, por outro codigo. Erro que fala de diretorio invalido
/// quando o diretorio esta correto custa um ciclo inteiro de diagnostico.
///
/// A MESMA REGRA EM DUAS COPIAS e a familia de defeito que mais se repetiu neste sistema: o par
/// (Environment, porta), o par (banco, papel) e a porta do receptor do QAS120 passaram todos por
/// isso. Uma copia so nao impede o esquecimento - impede que metade do sistema saiba e a outra
/// metade nao.
///
/// (O numero daquela porta NAO esta escrito aqui de proposito: ele vive em
/// <see cref="IngressosPrivadosReceptor"/>, e um teste reprova qualquer segunda copia dele no
/// codigo de producao - inclusive em comentario. Este paragrafo ja reprovou uma vez.)
///
/// AMPLIAR CONTINUA SENDO DELIBERADO. Acrescentar um ambiente aqui e um ato nominal, igual ao de
/// antes; o que mudou e que ele passou a valer para os dois leitores de uma vez. E NAO ENFRAQUECE
/// a guarda: o diretorio ainda tem de ser exatamente o que o systemd informou para ESTE processo
/// (CREDENTIALS_DIRECTORY), e um processo so recebe o diretorio da unidade sob a qual ele roda.
/// Conhecer o nome da unidade do vizinho nunca deu acesso ao diretorio dele.
///
/// Estes nomes sao os mesmos de instalar-motor-sd.sh (DEV110) e de ambiente-qas.sh, que os deriva
/// de SUF_UNIDADE. Renomear uma unidade sem mexer aqui faz aquele servico parar de subir.
/// </summary>
public static class UnidadesSystemd
{
    public static readonly UnidadesDoAmbiente Dev110 = new(
        "DEV110", "fugates-toledo-callback.service", "fugates-sd-protocolo.service",
        "fugates-acm-manual-retry.service");

    /// <remarks>
    /// SEM numero no nome, e nao e estilo: o QAS120 nasceu quando havia um ambiente de qualidade
    /// so (SUF_UNIDADE=qas). Renomear hoje pararia servico que esta no ar. A assimetria com o
    /// QAS130 e conhecida, e fica dita aqui.
    /// </remarks>
    public static readonly UnidadesDoAmbiente Qas120 = new(
        "QAS120", "fugates-callback-qas.service", "fugates-sd-protocolo-qas.service",
        "fugates-acm-manual-retry-qas.service");

    public static readonly UnidadesDoAmbiente Qas130 = new(
        "QAS130", "fugates-callback-qas130.service", "fugates-sd-protocolo-qas130.service",
        "fugates-acm-manual-retry-qas130.service");

    /// <remarks>
    /// QAS110, com numero no nome como o QAS130 - a omissao do QAS120 e herdada, nao convencao.
    /// Os nomes tem de ser os mesmos que ambiente-qas.sh deriva de SUF_UNIDADE=qas110.
    /// </remarks>
    public static readonly UnidadesDoAmbiente Qas110 = new(
        "QAS110", "fugates-callback-qas110.service", "fugates-sd-protocolo-qas110.service",
        "fugates-acm-manual-retry-qas110.service");

    public static readonly UnidadesDoAmbiente Prd = new(
        "PRD", "fugates-callback-prd.service", "fugates-sd-protocolo-prd.service",
        "fugates-acm-manual-retry-prd.service");

    public static readonly UnidadesDoAmbiente[] Aprovadas = [Dev110, Qas120, Qas130, Qas110, Prd];

    public static readonly IReadOnlyList<string> Receptores =
        [.. Aprovadas.Select(u => u.Receptor)];

    public static readonly IReadOnlyList<string> MotoresSd =
        [.. Aprovadas.Select(u => u.MotorSd)];

    /// <remarks>
    /// O servico de comandos de reenvio NAO usa LoadCredential - ele le os arquivos por caminho -,
    /// entao nao ha diretorio de credencial correspondente. O nome esta aqui de qualquer forma
    /// porque esta lista e "as unidades de cada ambiente", e manter o nome em outro lugar era
    /// justamente a copia que custou o dia 10/11/2026.
    /// </remarks>
    public static readonly IReadOnlyList<string> ComandosRetry =
        [.. Aprovadas.Select(u => u.ComandoRetry)];

    public static readonly IReadOnlyList<string> DiretoriosReceptor =
        [.. Aprovadas.Select(u => u.DiretorioReceptor)];

    public static readonly IReadOnlyList<string> DiretoriosMotorSd =
        [.. Aprovadas.Select(u => u.DiretorioMotorSd)];

    public static UnidadesDoAmbiente? PorAmbiente(string? nome)
        => nome is null ? null : Array.Find(Aprovadas,
            u => string.Equals(u.Ambiente, nome.Trim(), StringComparison.OrdinalIgnoreCase));
}
