using FugaTES.Aplicacao.Modelos.Guardian;

namespace FugaTES.Aplicacao.Configuracao;

/// <summary>
/// OS CAMPOS ADICIONAIS DO PROTOCOLO DE ACM, na numeracao que o Guardian aceita HOJE.
///
/// A numeracao e propriedade do GUARDIAN, nao de um fluxo nosso. Em 25/10/2026 ele aceitou a
/// trinca 1000=tipo de contrato, 1002=centro, 1003=operacao - captura congelada nos testes de
/// paridade. A numeracao usada hoje e:
///
///   1000 = tipo de PESAGEM ("E" ou "S"), o sentido
///   1001 = centro
///   1003 = "0"
///   1006 = ambiente
///
/// PROVA: protocolos 103, 105, 106 e 107, criados no Guardian do QAS120 em 09/11/2026 com
/// exatamente esta numeracao e aceitos. O 105 incluiu o 1003 e tambem passou.
///
/// O QUE ESTE COMENTARIO AFIRMAVA E ERA FALSO. Ate 09/11/2026 ele dizia que a trinca antiga
/// "foi RECUSADA com 400 em CodigoContrato" e que a nova "foi aceita no protocolo 98". As duas
/// afirmacoes eram minhas, nao do Guardian:
///
///   - o 400 daqueles contratos era {"CodigoContrato":["O contrato nao foi encontrado."]}, que
///     nao fala de campo adicional nenhum - o motor pedia o protocolo no mesmo ciclo em que
///     criava o contrato, e o Guardian ainda nao o enxergava;
///   - o protocolo 98 foi criado pelo OPERADOR, a mao, e nao pelo motor com esta numeracao.
///
/// A troca de numeracao, portanto, nao corrigiu o 400 - ela nao era a causa. A numeracao nova
/// esta certa pela prova acima, mas o motivo registrado estava errado, e um motivo errado manda
/// a proxima pessoa para o lugar errado: foi o que aconteceu, e custou uma tarde inteira.
///
/// A trinca ANTIGA nunca foi observada sendo recusada. Ela continua reconhecida pelos guardas,
/// e nao ha captura que a condene.
///
/// O 1006 e o mesmo campo de ambiente que o SD e o MM ja enviavam desde 07/11/2026
/// (<see cref="CampoAmbienteGuardian"/>); o ACM era o unico fluxo sem ele.
///
/// POR QUE DUAS LISTAS DE NUMEROS. Outros construtores de protocolo ainda montam a trinca antiga
/// (o fluxo de recebimento por snapshot do CPI, que nao tem tipo de pesagem nem ambiente em
/// maos). Enquanto eles existirem, os guardas tem de reconhecer os DOIS conjuntos - cada um
/// conferido inteiro. Qualquer outra combinacao continua recusada: nao e "aceita qualquer coisa",
/// sao duas formas nomeadas.
/// </summary>
public static class CamposAdicionaisAcm
{
    /// <summary>A numeracao que o Guardian aceita hoje.</summary>
    public static readonly int[] Numeros = [1000, 1001, 1003, CampoAmbienteGuardian.Numero];

    /// <summary>A trinca de 25/10/2026, que outros fluxos ainda montam.</summary>
    public static readonly int[] NumerosHistoricos = [1000, 1002, 1003];

    /// <summary>O valor fixo do 1003. Nao e a operacao do SAP: ver a doc da classe.</summary>
    public const string ValorCampo1003 = "0";

    public static bool Atuais(IEnumerable<int>? numeros) => Conjunto(numeros, Numeros);
    public static bool Historicos(IEnumerable<int>? numeros) => Conjunto(numeros, NumerosHistoricos);

    private static bool Conjunto(IEnumerable<int>? numeros, int[] esperado)
        => numeros is not null && numeros.Order().SequenceEqual(esperado.Order());

    /// <summary>
    /// O SENTIDO DEDUZIDO DO TIPO DE CONTRATO, para quem nao tem o tipo de pesagem em maos.
    ///
    /// E a regra do R170 lida ao contrario: o par aprovado e (AC3P,E) ou (AC3S,S), entao para um
    /// tipo aprovado o sentido esta determinado. Serve o fluxo de recebimento por snapshot do CPI,
    /// cujo <c>RecebimentoSapCpiMvp</c> nao carrega tipo de pesagem.
    ///
    /// NAO USAR onde o snapshot do contrato esta disponivel: la o <c>TipoPesagem</c> e o valor que
    /// o SAP mandou, e deduzir no lugar de ler esconderia justamente o par misturado que
    /// EscopoContratoAprovado existe para recusar.
    /// </summary>
    public static string? SentidoPorTipoContrato(string? tipoContrato) => tipoContrato switch
    {
        "AC3P" => "E",
        "AC3S" => "S",
        _ => null
    };

    /// <summary>
    /// Monta os quatro campos. Lanca quando falta o sentido ou o ambiente, em vez de completar
    /// com rotulo qualquer: o 1000 diz se a carga entra ou sai, e o 1006 diz de qual FugaTES o
    /// protocolo veio. Inventar um dos dois e escrever na etiqueta da balanca algo que ninguem
    /// decidiu.
    /// </summary>
    public static IReadOnlyList<CampoAdicionalGuardianSet26> Montar(
        string? tipoPesagem, string? centro, string? ambiente)
    {
        if (tipoPesagem is not ("E" or "S"))
            throw new ArgumentException("ACM_CAMPO_1000_TIPO_PESAGEM_INVALIDO", nameof(tipoPesagem));
        if (!CentrosAcm.EhPermitido(centro))
            throw new ArgumentException("ACM_CAMPO_1001_CENTRO_INVALIDO", nameof(centro));
        var nome = AmbientesBanco.PorNome(ambiente)?.Nome
            ?? throw new ArgumentException("ACM_CAMPO_1006_AMBIENTE_NAO_APROVADO", nameof(ambiente));
        return [new(1000, tipoPesagem), new(1001, centro!), new(1003, ValorCampo1003),
            new(CampoAmbienteGuardian.Numero, nome)];
    }
}
