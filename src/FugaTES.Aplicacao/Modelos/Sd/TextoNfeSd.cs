using System.Text.Json.Serialization;

namespace FugaTES.Aplicacao.Modelos.Sd;

/// <summary>
/// Passo 5: o texto de informacoes complementares da NF-e (elemento ZNFE) no cabecalho da remessa.
///
/// O texto NASCE da ordem de venda, com estrutura fixa e alguns espacos em branco - vendedor,
/// banco, pedido, contrato, temperatura, densidade, lacres, motorista, placas. O que a balanca
/// faz e PREENCHER os espacos vazios, nao escrever um texto novo.
///
/// Isto e o ponto perigoso do passo 5: o PATCH substitui o texto INTEIRO. Mandar so a nossa parte
/// apagaria vendedor, contrato e laudo. Por isso nada e composto sem o texto atual em maos.
/// </summary>
public static class TextoNfeSd
{
    public const string Elemento = "ZNFE";
    public const string Idioma = "PT";

    /// <summary>
    /// Rotulos conhecidos do texto que vem da ordem. Servem para delimitar onde termina o espaco
    /// de um campo e comeca o proximo - na mesma linha ha varios. Sem esta lista, "Lacres:" em
    /// "Lacres:  N dos envelopes...: 65593" pareceria preenchido.
    /// </summary>
    public static readonly string[] Rotulos =
    [
        "VENDEDOR:", "BANCO:", "PEDIDO(S):", "Contrato Nro:", "Agendamento:",
        // O PEDIDO DO CLIENTE tem rotulo PROPRIO, e nao e o "PEDIDO(S):" acima: um e o pedido na
        // Fuga, o outro e o numero que o cliente da ao mesmo pedido. Os dois aparecem no mesmo
        // texto, e por isso os dois precisam delimitar espaco - sem este aqui, o espaco de
        // "PEDIDO(S):" se estenderia por cima da palavra "Cliente".
        RotuloPedidoCliente,
        // O rotulo ANINHADO do protocolo, quando o cadastro ja o traz escrito dentro do espaco do
        // agendamento. Precisa estar aqui para delimitar o espaco de "Agendamento:" - ver
        // MapeadorTextoNfeSd.PreencherProtocolo, que escolhe entre os dois.
        RotuloProtocolo, "Número do Protocolo:",
        "Temperatura do CT:", "Temperatura:", "Densidade a 20 C:", "Densidade:",
        "Fator Correcao:", "LAUDO DE CERTIFICACAO:", "Lacres:",
        // "amostras testemunhas", separado. Estava grudado aqui, e o texto do SAP traz com espaco:
        // o rotulo nao era reconhecido, o espaco do lacre se estendia por cima dele ate "Mot.:",
        // parecia ja preenchido, e o lacre era descartado em silencio. Foi o que aconteceu na
        // remessa 80003915, em 05/11/2026, com o lacre 0150059,0150060 chegando e nao entrando.
        // A comparacao agora tolera diferenca de espaco (ver MapeadorTextoNfeSd.Casa), entao a
        // forma grudada de eventuais ordens antigas tambem continua sendo reconhecida.
        RotuloTestemunha,
        // Os dois modelos. A comparacao ignora caixa, entao "MOTORISTA:" cai em "Motorista:".
        "Mot.:", "Motorista:", "CPF:", "Placas:", "Placa:", "Lacre:", "Transportadora:",
        // O vizinho que CONTEM um rotulo nosso. Na remessa 80003934, em 06/11/2026, a ordem
        // trazia "Placa:  Placa Transportadora: " na mesma linha e deu dois defeitos de uma vez:
        //
        //   - o espaco de "Placa:" ia ate o proximo rotulo CONHECIDO, e como este nao era um
        //     deles o espaco engolia a palavra "Placa" dele, parecia preenchido, e a placa ficava
        //     de fora;
        //   - "Transportadora:" casa DENTRO dele, entao a transportadora foi escrita num campo
        //     que espera PLACA.
        //
        // Estar nesta lista resolve o primeiro. O segundo precisou tambem que a comparacao
        // recusasse casamento parcial - ver MapeadorTextoNfeSd.PedacoDeRotuloMaior.
        "Placa Transportadora:", "Placa Transportador:"
    ];

    /// <summary>
    /// Rotulo de cada dado da balanca, na ordem em que sao acrescentados ao fim.
    /// </summary>
    /// <remarks>
    /// EM CAIXA ALTA desde 04/12/2026, a pedido do operador, junto com o valor - ver
    /// <c>MapeadorTextoNfeSd.Limpar</c>. E "MOTORISTA:" por extenso, no lugar da abreviacao
    /// "Mot.:" que saia antes.
    ///
    /// ISTO E SO O QUE NOS ESCREVEMOS. Quando a ordem traz o rotulo pronto no molde, aquele
    /// rotulo e DELE e continua como esta: regra 1 da composicao - nada do texto existente e
    /// reescrito. E "Mot.:" segue reconhecido (ver <see cref="RotulosMotorista"/>), senao uma
    /// ordem que o traga ficaria com o campo vazio em cima e a nossa linha embaixo.
    /// </remarks>
    public const string RotuloLacre = "Lacres:";
    public const string RotuloPlaca = "PLACAS:";
    public const string RotuloMotorista = "MOTORISTA:";
    public const string RotuloCpf = "CPF:";

    /// <summary>
    /// EXISTEM DOIS MODELOS DE TEXTO no cadastro, confirmados pelo operador em 05/11/2026.
    ///
    /// Um escreve "Lacres:", "Placas:" e "Mot.:" numa linha so; o outro escreve "LACRES:",
    /// "PLACA:" e "MOTORISTA:", cada um na sua linha. Na remessa 80003917 - ordem 4292, setor 65 -
    /// nenhum rotulo nosso casou, e os valores foram todos para o fim do texto como linhas
    /// pendentes: a nota ficava com "PLACA:" vazio em cima e "Placas: JAK3F79" embaixo.
    ///
    /// A comparacao ignora caixa (ver MapeadorTextoNfeSd.Casa), entao "LACRES:" e "Lacres:" sao o
    /// mesmo rotulo e nao precisam de duas entradas. O que precisa de entrada propria e a palavra
    /// diferente: "PLACA:" no singular nao e "Placas:", e "MOTORISTA:" nao e "Mot.:".
    ///
    /// O PRIMEIRO de cada lista e o canonico: e ele que vai ao texto quando nenhum dos rotulos
    /// existe e o dado precisa ser acrescentado ao fim.
    /// </summary>
    /// <summary>
    /// O segundo tipo de lacre. Testemunha TAMBEM e lacre - muda a nomenclatura, nao a natureza:
    /// e o lacre do envelope de seguranca da amostra testemunha, e a nota tem um espaco proprio
    /// para ele, ao lado do espaco dos lacres de carga.
    ///
    /// Os dois chegam na MESMA "Observacao" do Guardian, separados por uma quebra de linha. A
    /// quebra e deliberada: foi a forma que o operador encontrou, em 05/11/2026, para dizer qual
    /// e qual, ja que o Guardian nao tem campo separado para os dois. Primeira linha e lacre de
    /// carga, segunda e testemunha.
    /// </summary>
    public const string RotuloTestemunha = "N dos envelopes de seguranca das amostras testemunhas:";

    /// <summary>
    /// O numero do protocolo do Guardian, pedido pelo operador em 02/12/2026 junto com o pedido do
    /// cliente. Os dois sao os ultimos campos pintados do documento de textos da nota.
    /// </summary>
    /// <remarks>
    /// <para>
    /// DOIS FORMATOS DE CADASTRO, e os dois foram vistos. O texto da remessa 80003849 traz so
    /// "Agendamento:" com o espaco vazio ate o fim da linha; o documento da Fuga mostra o
    /// resultado como "Agendamento: Numero do Protocolo: 198", ou seja, o rotulo aninhado e
    /// DIGITADO dentro daquele espaco. Entao este rotulo pode ja existir no texto ou nao, e a
    /// composicao tem de servir aos dois casos - ver MapeadorTextoNfeSd.PreencherProtocolo.
    /// </para>
    /// <para>
    /// A FORMA SEM ACENTO E A CANONICA porque e a que aparece nos textos de verdade; a acentuada
    /// entra na lista de delimitadores para o caso de alguem cadastrar assim. A comparacao ignora
    /// caixa, mas NAO ignora acento.
    /// </para>
    /// </remarks>
    public const string RotuloProtocolo = "Numero do Protocolo:";

    /// <summary>
    /// O pedido do cliente: o numero que o CLIENTE da ao pedido (A_SalesOrderItem.
    /// PurchaseOrderByCustomer), diferente do "PEDIDO(S):" da Fuga.
    /// </summary>
    public const string RotuloPedidoCliente = "PEDIDO(S) Cliente:";

    public static readonly string[] RotulosLacre = [RotuloLacre, "Lacre:"];
    public static readonly string[] RotulosTestemunha = [RotuloTestemunha];
    // "Placa:" no singular e OUTRA palavra, e por isso precisa de entrada propria; "Placas:" ja
    // esta coberto por "PLACAS:", porque a comparacao ignora caixa.
    public static readonly string[] RotulosPlaca = [RotuloPlaca, "Placa:"];
    // "Mot.:" FICA, mesmo o canonico tendo virado "MOTORISTA:" em 04/12/2026: ele e a abreviacao
    // que parte dos moldes usa, e tirar daqui faria o espaco dela deixar de ser encontrado - a
    // nota sairia com "Mot.:" vazio em cima e "MOTORISTA: FULANO" numa linha ao fim, que foi
    // exatamente o defeito da remessa 80003917 em 05/11/2026. "Motorista:" nao precisa de entrada:
    // a comparacao ignora caixa e "MOTORISTA:" ja o cobre.
    public static readonly string[] RotulosMotorista = [RotuloMotorista, "Mot.:"];
    public static readonly string[] RotulosCpf = [RotuloCpf];
    public static readonly string[] RotulosTransportadora = [RotuloTransportadora];

    /// <summary>O rotulo aninhado do protocolo, nas duas grafias. Ver <see cref="RotuloProtocolo"/>.</summary>
    public static readonly string[] RotulosProtocolo = [RotuloProtocolo, "Número do Protocolo:"];

    /// <summary>O espaco onde o protocolo entra quando o rotulo aninhado nao existe no cadastro.</summary>
    public const string RotuloAgendamento = "Agendamento:";

    public static readonly string[] RotulosPedidoCliente = [RotuloPedidoCliente];

    /// <summary>
    /// Transportadora, pedida pelo operador em 05/11/2026. Diferente dos quatro acima, este
    /// rotulo pode NAO existir no texto que vem da ordem - e tudo bem: quem nao acha o seu espaco
    /// vai numa linha ao fim, que e a regra 3 da composicao. O dado nao se perde.
    /// </summary>
    public const string RotuloTransportadora = "TRANSPORTADORA:";
}

/// <summary>O que a balanca tem a acrescentar. Campo nulo ou vazio significa "nao tenho".</summary>
public sealed record ComplementoTextoNfeSd(
    string? Lacre = null, string? Placa = null, string? Motorista = null, string? Cpf = null,
    // Lacre do envelope da amostra testemunha: o SEGUNDO tipo de lacre, com rotulo proprio na
    // nota. Chega na segunda linha da "Observacao" - ver TextoNfeSd.RotuloTestemunha.
    string? Testemunha = null,
    // Placa da CARRETA, pedida pelo operador em 04/11/2026. Vai junto com a do veiculo, no mesmo
    // rotulo "Placas:" - que ja nasce no plural no texto da ordem de venda.
    string? PlacaCarreta = null,
    // Transportadora, pedida em 05/11/2026: CODIGO E NOME, os dois no mesmo rotulo proprio -
    // "14300001 - Transporte Jabuti". O Guardian manda os dois campos separados.
    string? TransportadoraCodigo = null,
    string? TransportadoraNome = null,
    // Protocolo do Guardian e pedido do cliente, pedidos em 02/12/2026. NAO vem da balanca como os
    // de cima: o protocolo e nosso - esta no registro de protocolos do SD - e o pedido do cliente e
    // da ordem de venda. Por isso quem compoe os passa explicitamente, em vez de sairem do payload
    // do Guardian (que traz, destes, apenas a ordem e a linha).
    string? Protocolo = null,
    string? PedidoCliente = null)
{
    public bool TemAlgo => !string.IsNullOrWhiteSpace(Lacre) || !string.IsNullOrWhiteSpace(Placa)
        || !string.IsNullOrWhiteSpace(Motorista) || !string.IsNullOrWhiteSpace(Cpf)
        || !string.IsNullOrWhiteSpace(PlacaCarreta) || !string.IsNullOrWhiteSpace(Transportadora)
        || !string.IsNullOrWhiteSpace(Testemunha)
        || !string.IsNullOrWhiteSpace(Protocolo) || !string.IsNullOrWhiteSpace(PedidoCliente);

    /// <summary>
    /// A transportadora como vai para o texto: "codigo - nome". So um deles, vai sozinho - perder
    /// o dado seria pior do que mostra-lo incompleto, a mesma regra das duas placas.
    /// </summary>
    public string? Transportadora
    {
        get
        {
            var codigo = TransportadoraCodigo?.Trim();
            var nome = TransportadoraNome?.Trim();
            if (string.IsNullOrEmpty(codigo)) return string.IsNullOrEmpty(nome) ? null : nome;
            if (string.IsNullOrEmpty(nome)) return codigo;
            // Codigo e nome iguais nao viram "X - X".
            return string.Equals(codigo, nome, StringComparison.OrdinalIgnoreCase)
                ? nome : codigo + " - " + nome;
        }
    }

    /// <summary>
    /// As duas placas como vao para o texto: "veiculo / carreta". So uma delas, vai sozinha; a
    /// carreta sem o veiculo tambem - perder o dado seria pior do que mostra-lo incompleto.
    /// </summary>
    public string? Placas
    {
        get
        {
            var veiculo = Placa?.Trim();
            var carreta = PlacaCarreta?.Trim();
            if (string.IsNullOrEmpty(veiculo)) return string.IsNullOrEmpty(carreta) ? null : carreta;
            if (string.IsNullOrEmpty(carreta)) return veiculo;
            // Mesma placa nos dois campos nao vira "ABC1234 / ABC1234".
            return string.Equals(veiculo, carreta, StringComparison.OrdinalIgnoreCase)
                ? veiculo : veiculo + " / " + carreta;
        }
    }
}

/// <summary>O texto como esta hoje no SAP. Nulo em <see cref="Texto"/> significa que nao existe.</summary>
public sealed record TextoNfeSdAtual(string? Texto, string? ETag)
{
    public bool Existe => Texto is not null;
}

/// <summary>Corpo do PATCH: so o texto muda.</summary>
public sealed record AlterarTextoNfeSdRequest(
    [property: JsonPropertyName("TextElementText")] string Texto);

/// <summary>Corpo do POST, quando ainda nao ha texto: precisa dizer qual elemento e qual idioma.</summary>
public sealed record CriarTextoNfeSdRequest(
    [property: JsonPropertyName("TextElement")] string Elemento,
    [property: JsonPropertyName("Language")] string Idioma,
    [property: JsonPropertyName("TextElementText")] string Texto);
