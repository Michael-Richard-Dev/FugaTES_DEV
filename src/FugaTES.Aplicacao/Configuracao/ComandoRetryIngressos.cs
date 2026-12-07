namespace FugaTES.Aplicacao.Configuracao;

/// <summary>O canal de comandos de reenvio de UM ambiente: o par (ambiente, porta), indivisivel.</summary>
public sealed record ComandoRetryIngresso(string Ambiente, int Porta)
{
    /// <summary>O ambiente de banco deste canal - o UNICO em que um comando dele pode gravar.</summary>
    public AmbienteBanco? Banco => AmbientesBanco.PorNome(Ambiente);
}

/// <summary>
/// AS PORTAS DO SERVICO DE COMANDOS DE REENVIO, uma por ambiente.
///
/// POR QUE ESTA CLASSE EXISTE. Ate 10/11/2026 a porta 18763 estava CRAVADA em sete lugares: o
/// Listen do host, o padrao do tunel, a guarda que recusava qualquer outra, as duas pontas do
/// "-L" do ssh, o connect de prova e o Uri do cliente. Havia um servico so - o do DEV110 - e o
/// botao "Reenviar" do desktop do QAS120 apontava, por construcao, para o servico do DEV: se
/// chegasse a passar pelas guardas de perfil, reprocessaria contra o BANCO DO DEV110.
///
/// Na pratica nao chegava: o perfil do QAS120 foi removido em 09/11/2026 justamente por apontar
/// para o DEV, e o resultado era o botao nao fazer nada e nao dizer nada. O operador clicava
/// todas as noites e ia criar o protocolo a mao no Postman - por semanas.
///
/// A PORTA LOCAL TAMBEM E DO AMBIENTE, e isso nao e simetria gratuita. O "-L" levava
/// 127.0.0.1:18763 fixo na ponta local: dois desktops na MESMA maquina Windows - o do DEV110 e o
/// do QAS120 - disputariam a porta local, e o segundo tunel falharia ou, pior, o cliente de um
/// ambiente falaria pelo tunel do outro. Com a porta local saindo da mesma linha da tabela, cada
/// ambiente tem o seu caminho inteiro.
///
/// 18763 E DO DEV110 E NAO SE MEXE: e o servico que esta no ar, e renumerar para ganhar simetria
/// pararia producao. As duas seguintes LIVRES foram tomadas para o QAS - 18764 e 18765 ja sao as
/// portas de LEITURA do QAS120 e do QAS130 (ver <see cref="LeituraPrivadaIngressos"/>), e 18761 e
/// 18762 estao na lista de reservadas do receptor do DEV.
///
/// Os instaladores conferem a porta ANTES de criar a unidade, como o da leitura faz: tabela que
/// afirma porta livre nao prova nada sobre a maquina.
/// </summary>
public static class ComandoRetryIngressos
{
    /// <summary>O servico que ja existe: fugates-acm-manual-retry, do DEV110.</summary>
    public static readonly ComandoRetryIngresso Dev110 = new("DEV110", 18763);
    public static readonly ComandoRetryIngresso Qas120 = new("QAS120", 18766);
    public static readonly ComandoRetryIngresso Qas130 = new("QAS130", 18767);

    /// <remarks>
    /// 18769 e a seguinte livre: 18768 passou a ser a LEITURA do QAS110 (ver
    /// <see cref="LeituraPrivadaIngressos"/>). Aprovada pelo operador em 26/11/2026.
    /// </remarks>
    public static readonly ComandoRetryIngresso Qas110 = new("QAS110", 18769);

    public static readonly ComandoRetryIngresso Prd = new("PRD", 18771);

    public static readonly ComandoRetryIngresso[] Aprovados = [Dev110, Qas120, Qas130, Qas110, Prd];

    /// <summary>
    /// O canal de um ambiente, ou nulo quando o nome nao e de ambiente aprovado.
    ///
    /// NOME AUSENTE VALE DEV110 de proposito: o unico perfil de comando que existe hoje e o do
    /// DEV110, escrito antes desta tabela, e ele nao declara ambiente. Recusar o perfil sem o
    /// campo novo pararia o servico que esta no ar na proxima publicacao, para ganhar rigor -
    /// troca ruim. Quem escreve perfil novo declara o ambiente, e o host confere o par contra o
    /// banco que a configuracao de runtime aponta.
    /// </summary>
    public static ComandoRetryIngresso? Por(string? ambiente)
        => string.IsNullOrWhiteSpace(ambiente)
            ? Dev110
            : Array.Find(Aprovados, i => string.Equals(i.Ambiente, ambiente.Trim(), StringComparison.OrdinalIgnoreCase));

    /// <summary>
    /// A PORTA DE UM AMBIENTE, recusando pelo NOME quando ele nao esta na tabela - em vez de cair
    /// num padrao. Cair num padrao e exatamente o que o literal 18763 fazia.
    /// </summary>
    public static int PortaDe(string? ambiente)
        => Por(ambiente)?.Porta ?? throw new InvalidOperationException("ACM_COMMAND_ENVIRONMENT_REJECTED");

    /// <summary>
    /// O PAR (ambiente declarado, banco de verdade) TEM DE FECHAR.
    ///
    /// E a mesma forma do par (banco, papel) e do par de ingresso da admissao: o nome declarado no
    /// perfil nao prova nada sozinho. Um perfil que diz "QAS120" apontando para a configuracao de
    /// runtime do DEV110 abriria a porta do QAS e gravaria no banco do DEV - cruzamento com
    /// credencial legitima e sem erro nenhum, que e o estrago mais caro possivel aqui.
    /// </summary>
    public static bool ParConfere(string? ambienteDeclarado, AmbienteBanco? bancoDoRuntime)
        => Por(ambienteDeclarado) is { } ingresso && bancoDoRuntime is not null &&
           string.Equals(ingresso.Ambiente, bancoDoRuntime.Nome, StringComparison.Ordinal);
}
