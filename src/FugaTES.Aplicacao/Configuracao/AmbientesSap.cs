namespace FugaTES.Aplicacao.Configuracao;

/// <summary>Um ambiente do SAP: a origem e o client, que so valem JUNTOS.</summary>
public sealed record AmbienteSap(string Nome, string Origem, string SapClient);

/// <summary>
/// Os ambientes do SAP com que o FugaTES pode falar.
///
/// Ate 05/11/2026 existia um so, e ele estava escrito como CONSTANTE em catorze arquivos - varios
/// deles lancando excecao quando a origem ou o client nao batiam. Isso nao era descuido: era o que
/// impedia o sistema de escrever num SAP que ninguem aprovou. A lista abaixo preserva essa
/// propriedade; o que muda e que agora ha dois nomes nela, em vez de um literal repetido.
///
/// O PAR E INDIVISIVEL. Origem e client sao conferidos juntos, nunca um sem o outro. Separa-los
/// aceitaria o host de DEV com o client de QAS - uma combinacao que nao existe e que, se existisse,
/// gravaria no sistema errado. E por isso que <see cref="EhAprovado"/> recebe os dois.
///
/// NAO HA CHAVE DE CONFIGURACAO dizendo "este processo e o de QAS". Ela seria uma terceira fonte
/// de verdade, capaz de discordar das outras duas. O ambiente de um processo e o par que ele tem
/// configurado: se o par e aprovado, o processo e daquele ambiente, e cada chamada e conferida
/// contra o par DELE - nao contra a lista inteira. Um processo de DEV continua sem alcancar o QAS.
///
/// Isso importa mais aqui do que pareceria: o operador confirmou em 05/11/2026 que as credenciais
/// dos dois ambientes SAO AS MESMAS. A senha, portanto, nao separa nada - este guarda e a unica
/// coisa entre um processo mal configurado e o SAP errado.
/// </summary>
public static class AmbientesSap
{
    /// <summary>Desenvolvimento. O unico que existia ate 05/11/2026.</summary>
    public static readonly AmbienteSap Dev110 =
        new("DEV110", "https://vhfufds4ci.sap.fugacouros.com.br:44300", "110");

    /// <summary>
    /// Qualidade. A URL difere da de DEV por uma letra - "ds4ci" vira "qs4ci" -, o que e
    /// exatamente o tipo de diferenca que passa despercebida numa revisao. Esta e a razao de o par
    /// ser conferido inteiro e de os dois nomes estarem aqui, lado a lado, em vez de espalhados.
    /// </summary>
    public static readonly AmbienteSap Qas120 =
        new("QAS120", "https://vhfufqs4ci.sap.fugacouros.com.br:44300", "120");

    /// <summary>
    /// Qualidade 130. MESMA ORIGEM DO QAS120 - um servidor SAP servindo dois clients, confirmado
    /// pelo operador em 09/11/2026.
    ///
    /// ISSO MUDA O RISCO, e por isso esta escrito aqui. Entre DEV110 e QAS120 havia duas defesas:
    /// a origem diferia por uma letra E o client diferia. Entre QAS120 e QAS130 so o CLIENT
    /// separa - a origem e byte a byte a mesma. Um processo com o client trocado deixa de ser
    /// "par nao aprovado" (recusa) e passa a ser OUTRO AMBIENTE APROVADO, que grava no SAP errado
    /// sem nada recusar.
    ///
    /// Por isso o par continua sendo conferido inteiro em cada chamada, e por isso o banco e os
    /// papeis do QAS130 sao proprios (ver AmbientesBanco): se o client estiver trocado mas a
    /// cadeia de conexao for a do ambiente certo, o PAR (banco, papel) nao fecha e o processo
    /// recusa a partida. As duas listas se cobrem.
    /// </summary>
    public static readonly AmbienteSap Qas130 =
        new("QAS130", "https://vhfufqs4ci.sap.fugacouros.com.br:44300", "130");

    /// <summary>
    /// Qualidade 110. MESMA ORIGEM dos outros dois QAS e o MESMO CLIENT do DEV110.
    ///
    /// LEIA ISTO ANTES DE MEXER: este e o primeiro ambiente em que NENHUM dos dois campos do par
    /// separa sozinho.
    ///
    ///   contra QAS120 e QAS130 -> a origem e byte a byte a mesma; so o client separa (110/120/130)
    ///   contra DEV110          -> o client e o MESMO ("110"); so a origem separa, e ela difere por
    ///                             UMA LETRA: "vhfufds4ci" (DEV) e "vhfufqs4ci" (QAS)
    ///
    /// Entre DEV110 e QAS120 havia duas defesas, e o comentario desta classe dizia que a diferenca
    /// de uma letra "e exatamente o tipo de diferenca que passa despercebida numa revisao". Com o
    /// QAS110 essa letra passa a ser a UNICA coisa que separa dois ambientes de client igual: uma
    /// origem trocada aqui nao da "par nao aprovado", da o OUTRO ambiente aprovado - o DEV110 -, e
    /// grava no SAP errado sem nada recusar.
    ///
    /// E por isso que o par continua conferido INTEIRO em cada chamada, e por isso o banco e os
    /// papeis do QAS110 sao proprios (ver AmbientesBanco.Qas110): com o par SAP fechando como o do
    /// vizinho, o que recusa a partida e o par (banco, papel), que nao fecha.
    ///
    /// A URL do servico de pesagem deste ambiente, informada pelo operador em 26/11/2026:
    /// https://vhfufqs4ci.sap.fugacouros.com.br:44300/sap/opu/odata/sap/ZUI_ACM_RECPESAGEM/ReceberPesagem?sap-client=110
    /// </summary>
    public static readonly AmbienteSap Qas110 =
        new("QAS110", "https://vhfufqs4ci.sap.fugacouros.com.br:44300", "110");

    public static readonly AmbienteSap[] Aprovados = [Dev110, Qas120, Qas130, Qas110];

    /// <summary>
    /// Ambientes que existem em <see cref="AmbientesBanco"/> mas AINDA NAO TEM PAR SAP.
    ///
    /// POR QUE ESTA LISTA EXISTE. Em 07/12/2026 o ambiente de producao foi criado com banco,
    /// papeis, portas, unidades, rota e maquina proprios, mas o par produtivo - origem e client -
    /// ainda nao havia sido publicado pelo time do SAP. Poderia ter sido posto aqui um valor
    /// provisorio; seria a pior escolha possivel, porque um par PROVISORIO e um par APROVADO:
    /// passaria o <see cref="EhAprovado"/> e o processo escreveria, confiante, no endereco errado.
    /// A ausencia e mais segura que um palpite, e e ela que esta registrada aqui.
    ///
    /// O QUE ISSO CAUSA, de proposito: todo caminho que fale com o SAP recusa o PRD, porque o par
    /// dele nao e aprovado. Banco, instalacao, portas e unidades podem ser criados e conferidos
    /// desde ja; o SAP so entra quando houver endereco confirmado.
    ///
    /// E QUANDO ENTRAR, esta lista tem de ser esvaziada na MESMA mudanca - o teste
    /// <c>Nenhum_ambiente_aguardando_ja_tem_par</c> falha se o nome ficar nos dois lugares. Sem
    /// isso a lista envelheceria dizendo "falta configurar" sobre um ambiente ja configurado, que
    /// e pior do que nao dizer nada.
    /// </summary>
    public static readonly string[] AguardandoPar = ["PRD"];

    /// <summary>Se este ambiente ja tem par SAP. Falso para quem esta em <see cref="AguardandoPar"/>.</summary>
    public static bool TemPar(string? ambiente)
        => ambiente is not null && Array.Exists(Aprovados,
            a => string.Equals(a.Nome, ambiente.Trim(), StringComparison.OrdinalIgnoreCase));

    /// <summary>
    /// O ambiente deste par, ou nulo quando o par nao e de nenhum ambiente aprovado - inclusive
    /// quando origem e client existem mas pertencem a ambientes diferentes.
    /// </summary>
    public static AmbienteSap? Por(string? origem, string? sapClient)
    {
        var o = origem?.Trim();
        var c = sapClient?.Trim();
        if (string.IsNullOrEmpty(o) || string.IsNullOrEmpty(c)) return null;
        return Aprovados.FirstOrDefault(a =>
            string.Equals(a.Origem, o, StringComparison.Ordinal) &&
            string.Equals(a.SapClient, c, StringComparison.Ordinal));
    }

    public static bool EhAprovado(string? origem, string? sapClient) => Por(origem, sapClient) is not null;

    /// <summary>
    /// O ambiente de uma URL ja montada, pela origem dela mais o client informado. Nao le o
    /// sap-client da query de proposito: quem conhece o client do processo e o perfil, e uma URL
    /// que traga outro deve ser recusada por quem a comparar com o perfil - nao absolvida aqui.
    /// </summary>
    public static AmbienteSap? Por(Uri? uri, string? sapClient)
        => uri is { IsAbsoluteUri: true } ? Por(uri.GetLeftPart(UriPartial.Authority), sapClient) : null;

    /// <summary>
    /// Se esta origem e a de algum ambiente aprovado, sem olhar client.
    ///
    /// E MAIS FRACO do que <see cref="EhAprovado"/> e serve a um caso so: guardas de transporte,
    /// que veem a requisicao e nao o perfil, e cuja pergunta e "este host e um SAP nosso?". Quem
    /// tem o par em maos usa <see cref="EhAprovado"/>; usar este no lugar daquele aceitaria o host
    /// de um ambiente com o client do outro, que e justamente o que nao pode passar.
    /// </summary>
    public static bool EhOrigemAprovada(string? origem)
    {
        var o = origem?.Trim();
        return !string.IsNullOrEmpty(o) && Aprovados.Any(a => string.Equals(a.Origem, o, StringComparison.Ordinal));
    }
}
