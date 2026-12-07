namespace FugaTES.Aplicacao.Configuracao;

/// <summary>
/// O ingresso privado de UM receptor: o rotulo que o perfil declara, a porta em que ele escuta e
/// o ambiente de banco a que pertence. Os tres valem JUNTOS.
/// </summary>
/// <param name="Rotulo">
/// O valor da chave de ambiente no perfil do receptor. NAO E SEMPRE O NOME DO AMBIENTE: o DEV110
/// declara "DEV". Ver a nota em <see cref="IngressosPrivadosReceptor"/>.
/// </param>
/// <param name="Porta">A porta privada em que aquele receptor escuta, no laco.</param>
/// <param name="Ambiente">O ambiente de banco correspondente.</param>
public sealed record IngressoPrivadoReceptor(string Rotulo, int Porta, AmbienteBanco Ambiente);

/// <summary>
/// OS INGRESSOS PRIVADOS DOS RECEPTORES, NUM LUGAR SO - E A PORTA EXISTE UMA VEZ SO.
///
/// O par (rotulo, porta) e a admissao de um receptor. Ele e indivisivel pela mesma razao do par
/// origem+sap-client e do par banco+papel: aceitar o rotulo de um ambiente na porta de outro
/// admitiria trafego de um ambiente por um canal autorizado para o outro.
///
/// POR QUE ESTA LISTA NASCEU EM 09/11/2026. A porta 18087 do QAS120 estava escrita TRES vezes:
/// na lista do ToledoCallbackAdmission, na conferencia de configuracao do SapCorporatePrivateIngress
/// e, de novo, na conferencia da conexao do mesmo arquivo. Tres copias do mesmo numero, e as duas
/// ultimas no mesmo arquivo. Acrescentar o QAS130 por copia faria seis.
///
/// Essa e a familia de defeito que mais custou nesta semana - a mesma regra em duas copias,
/// corrigida numa so. Com a lista aqui, a porta de um ambiente e UM literal, e quem nao a usar
/// aparece numa busca.
///
/// O ROTULO NAO E O NOME DO AMBIENTE, e isso e herdado, nao escolhido. O receptor do DEV110
/// declara Environment="DEV" no perfil dele, de quando havia um ambiente so; os dois QAS declaram
/// o proprio nome. Renomear o do DEV exigiria editar o perfil de um servico que esta no ar em
/// producao, e nao ha ganho que pague isso - entao a assimetria fica AQUI, dita em voz alta, em
/// vez de espalhada por quem compara strings.
///
/// QUEM ACEITA O QUE CONTINUA SENDO DECISAO DE CADA FLUXO. Esta lista diz qual e a porta de cada
/// ambiente; ela NAO diz que todo fluxo serve a todos. O ingresso de contratos do SAP, por
/// exemplo, e aprovado so para os QAS - ele le a porta daqui e recusa o DEV por conta propria.
/// </summary>
public static class IngressosPrivadosReceptor
{
    /// <summary>
    /// DEV110, que declara o rotulo "DEV". A porta 18086 e a do receptor que esta em producao;
    /// mudar qualquer um dos dois valores para o DEV e mexer no que esta no ar.
    /// </summary>
    public static readonly IngressoPrivadoReceptor Dev110 =
        new("DEV", 18086, AmbientesBanco.Dev110);

    public static readonly IngressoPrivadoReceptor Qas120 =
        new("QAS120", 18087, AmbientesBanco.Qas120);

    /// <summary>
    /// QAS130. A porta 18088 foi escolhida pelo operador em 09/11/2026, na sequencia das outras
    /// duas, e e por ela que o Guardian vai alcancar este receptor.
    /// </summary>
    public static readonly IngressoPrivadoReceptor Qas130 =
        new("QAS130", 18088, AmbientesBanco.Qas130);

    /// <summary>
    /// QAS110. A porta 18089 segue a sequencia das outras tres (18086, 18087, 18088) e foi
    /// aprovada pelo operador em 26/11/2026; e por ela que o Guardian e o SAP alcancam este
    /// receptor.
    ///
    /// O rotulo e o NOME do ambiente, como nos dois QAS - a assimetria do "DEV" nao se repete em
    /// ambiente novo.
    /// </summary>
    public static readonly IngressoPrivadoReceptor Qas110 =
        new("QAS110", 18089, AmbientesBanco.Qas110);

    /// <summary>
    /// Producao. A porta e PROPRIA e nao reaproveita a do DEV110, apesar de ser outra maquina e
    /// nao haver colisao real: a tabela casa porta com ambiente, e um numero compartilhado faria o
    /// par (rotulo, porta) fechar para dois ambientes. Decidido com o operador em 07/12/2026.
    /// </summary>
    public static readonly IngressoPrivadoReceptor Prd =
        new("PRD", 18090, AmbientesBanco.Prd);

    public static readonly IngressoPrivadoReceptor[] Aprovados = [Dev110, Qas120, Qas130, Qas110, Prd];

    /// <summary>
    /// O ingresso deste par, ou nulo quando o par nao e de nenhum ingresso aprovado - inclusive
    /// quando rotulo e porta existem mas pertencem a receptores diferentes.
    /// </summary>
    public static IngressoPrivadoReceptor? Por(string? rotulo, int porta)
        => rotulo is null ? null
            : Array.Find(Aprovados, i => string.Equals(i.Rotulo, rotulo, StringComparison.Ordinal) && i.Porta == porta);

    /// <summary>
    /// O ingresso de um ambiente de banco. Para quem JA sabe o ambiente e precisa da porta - e e
    /// assim que o literal da porta deixa de existir em cada lado.
    /// </summary>
    public static IngressoPrivadoReceptor? PorAmbiente(AmbienteBanco? ambiente)
        => ambiente is null ? null : Array.Find(Aprovados, i => i.Ambiente == ambiente);
}
