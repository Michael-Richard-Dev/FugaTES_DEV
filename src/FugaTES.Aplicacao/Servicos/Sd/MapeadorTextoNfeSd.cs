using System.Text.Json;
using FugaTES.Aplicacao.Modelos.Sd;

namespace FugaTES.Aplicacao.Servicos.Sd;

/// <summary>
/// Passo 5: compoe o texto ZNFE preenchendo os espacos vazios do que veio da ordem de venda.
///
/// Tres regras, nesta ordem de importancia:
///   1. nada do texto existente e removido ou reescrito;
///   2. espaco JA preenchido pela ordem nao e tocado - o que veio do negocio vale mais do que o
///      que veio da balanca;
///   3. dado que nao encontrou o seu rotulo nao se perde: vai numa linha ao fim, visivel.
/// </summary>
public static class MapeadorTextoNfeSd
{
    public static readonly JsonSerializerOptions JsonOpcoes = new(JsonSerializerDefaults.Web);

    public static string Serializar<T>(T corpo) => JsonSerializer.Serialize(corpo, JsonOpcoes);

    /// <summary>
    /// O que fazer com um dado quando NENHUM dos seus rotulos existe no texto que veio da ordem.
    /// Sao tres casos, e nao dois: ate 03/12/2026 isto era um booleano, e o terceiro caso nao
    /// cabia nele.
    /// </summary>
    private enum SemEspacoNoTexto
    {
        /// <summary>
        /// Nao entra. Para o campo que o PROPRIO CADASTRO decide se existe - ver
        /// <see cref="PreencherProtocolo"/> e o pedido do cliente.
        /// </summary>
        NaoEntra,

        /// <summary>Linha ao fim com o rotulo canonico na frente. A regra 3.</summary>
        LinhaComRotulo,

        /// <summary>
        /// Linha ao fim com SO O VALOR. Para o dado que ja chega rotulado pelo operador: por o
        /// nosso rotulo na frente produziria "Lacres: LACRES: 123654".
        /// </summary>
        LinhaSoComValor,
    }

    // Cada dado aceita mais de um rotulo, porque existem dois modelos de texto no cadastro. O
    // primeiro da lista e o canonico: e o que vai ao texto quando nenhum deles existe.
    private static readonly (string[] Rotulos, Func<ComplementoTextoNfeSd, string?> Valor, SemEspacoNoTexto SemEspaco)[] Campos =
    [
        // OS DOIS LACRES VAO SEM O NOSSO ROTULO quando nao ha espaco para eles, decisao do
        // operador em 03/12/2026, na remessa 80000347. A razao e que estes dois - e so estes - vem
        // da "Observacao" do Guardian, que e texto livre: o operador ja digita "LACRES:",
        // "LACRE:" ou o nome que o caso pedir. O nosso rotulo na frente duplicava o dele, e a nota
        // saia com "Lacres: LACRES: 123654,123654,123654.".
        //
        // NO ESPACO DA ORDEM NADA MUDA. Quando o cadastro traz "Lacres:" pronto no texto, e o
        // rotulo DELE, e continua valendo - este caso so vale para a linha que nos acrescentamos.
        (TextoNfeSd.RotulosLacre, c => c.Lacre, SemEspacoNoTexto.LinhaSoComValor),
        // O segundo tipo de lacre, com rotulo proprio. Vem logo depois do de carga, que e a ordem
        // em que os dois aparecem na nota.
        (TextoNfeSd.RotulosTestemunha, c => c.Testemunha, SemEspacoNoTexto.LinhaSoComValor),

        // OS AUTOMATICOS MANTEM O ROTULO. Placa, motorista, CPF e transportadora nao passam pela
        // observacao: sao campos proprios da pesagem e chegam como valor puro. Sem o rotulo, a
        // nota teria "MIGUEL JUAREZ CLARO" e "65912373053" soltos, sem dizer o que sao.
        (TextoNfeSd.RotulosPlaca, c => c.Placas, SemEspacoNoTexto.LinhaComRotulo),
        (TextoNfeSd.RotulosMotorista, c => c.Motorista, SemEspacoNoTexto.LinhaComRotulo),
        (TextoNfeSd.RotulosCpf, c => c.Cpf, SemEspacoNoTexto.LinhaComRotulo),
        (TextoNfeSd.RotulosTransportadora, c => c.Transportadora, SemEspacoNoTexto.LinhaComRotulo),

        // O PEDIDO DO CLIENTE NAO VAI AO FIM, e e aqui que o FLUXO aparece no texto. O documento
        // de textos da Fuga mostra o rotulo so em parte dos fluxos: casca, fibra, glicerina,
        // biodiesel e exportacao indireta o tem; acido graxo e borra, nao. Quem decide nao somos
        // nos - e o modelo de texto que vem da ordem daquele fluxo. Acrescentar o rotulo ao fim de
        // uma nota que nao o preve seria inventar linha em nota fiscal.
        (TextoNfeSd.RotulosPedidoCliente, c => c.PedidoCliente, SemEspacoNoTexto.NaoEntra)
    ];

    /// <summary>A linha que vai ao fim: com o rotulo canonico ou so o valor, conforme o campo.</summary>
    private static string LinhaDoFim(SemEspacoNoTexto semEspaco, string[] rotulos, string valor)
        => semEspaco == SemEspacoNoTexto.LinhaComRotulo ? rotulos[0] + " " + valor : valor;

    /// <summary>
    /// Texto final. Com <paramref name="textoAtual"/> nulo ou vazio (remessa sem texto ainda),
    /// devolve so as linhas da balanca - nao ha o que preservar.
    /// </summary>
    public static string Compor(string? textoAtual, ComplementoTextoNfeSd complemento)
    {
        ArgumentNullException.ThrowIfNull(complemento);
        if (!complemento.TemAlgo)
            throw new RemessaSdBloqueadaException("SD_TEXTO_SEM_COMPLEMENTO",
                "A pesagem não trouxe lacre, placa, motorista nem CPF; não há o que acrescentar.");

        if (string.IsNullOrWhiteSpace(textoAtual))
            return string.Join("\n", Campos
                // Sem texto da ordem nao ha cadastro que preveja os campos do NaoEntra.
                .Where(c => c.SemEspaco != SemEspacoNoTexto.NaoEntra)
                .Select(c => (c.SemEspaco, c.Rotulos, Valor: Limpar(c.Valor(complemento))))
                .Where(c => c.Valor is not null)
                .Select(c => LinhaDoFim(c.SemEspaco, c.Rotulos, c.Valor!)));

        var texto = PreencherProtocolo(textoAtual, Limpar(complemento.Protocolo));
        var pendentes = new List<string>();

        foreach (var (rotulos, obter, semEspaco) in Campos)
        {
            var valor = Limpar(obter(complemento));
            if (valor is null) continue;

            var posicao = PosicaoDoEspaco(texto, rotulos);
            // Nenhum dos rotulos existe no texto: o dado vai ao fim - com o rotulo canonico, ou so
            // o valor quando ele ja vem rotulado -, ou nao vai a lugar nenhum, quando o campo e
            // daqueles que so existem se o cadastro os previu.
            if (posicao is null)
            {
                if (semEspaco != SemEspacoNoTexto.NaoEntra)
                    pendentes.Add(LinhaDoFim(semEspaco, rotulos, valor));
                continue;
            }

            var (inicio, fim) = posicao.Value;
            // Ja preenchido pela ordem: nao se toca. Regra 2.
            if (texto[inicio..fim].Trim().Length > 0) continue;

            // O espaco em branco que estava ali tambem SEPARAVA deste campo o proximo da linha.
            // Sem repor a separacao, "Lacres:" e "N dos envelopes" ficariam colados.
            var separa = fim < texto.Length && texto[fim] != '\n';
            texto = texto[..inicio] + " " + valor + (separa ? " " : "") + texto[fim..];
        }

        return pendentes.Count == 0 ? texto : texto.TrimEnd() + "\n" + string.Join("\n", pendentes);
    }

    /// <summary>
    /// O numero do protocolo do Guardian no espaco do agendamento.
    /// </summary>
    /// <remarks>
    /// <para>
    /// TEM PASSO PROPRIO porque o VALOR muda conforme o rotulo que o cadastro trouxe, e isso o
    /// laco generico nao sabe fazer:
    /// </para>
    /// <list type="bullet">
    /// <item>o cadastro ja traz "Numero do Protocolo:" - entra so o numero, depois dele;</item>
    /// <item>o cadastro traz so "Agendamento:" (e o caso do texto real da remessa 80003849) -
    /// entra "Numero do Protocolo: 198", que e como o documento da Fuga mostra a nota pronta;</item>
    /// <item>o cadastro nao traz nenhum dos dois - NAO entra nada, e nao vai ao fim.</item>
    /// </list>
    /// <para>
    /// O TERCEIRO CASO E O FLUXO. No documento da Fuga, a exportacao indireta e o unico bloco sem
    /// linha de agendamento: ela nao tem protocolo na nota. Quem sabe disso e o modelo de texto da
    /// ordem daquele fluxo, nao o FugaTES - e por isso a ausencia do rotulo e tratada como
    /// "este fluxo nao quer o protocolo", e nao como "faltou espaco, joga ao fim".
    /// </para>
    /// <para>
    /// Espaco JA preenchido continua intocado, como todo o resto: regra 2.
    /// </para>
    /// </remarks>
    private static string PreencherProtocolo(string texto, string? protocolo)
    {
        if (protocolo is null) return texto;

        // O rotulo aninhado vence, quando existe: e o espaco mais especifico.
        var posicao = PosicaoDoEspaco(texto, TextoNfeSd.RotulosProtocolo);
        var valor = protocolo;

        if (posicao is null)
        {
            posicao = PosicaoDoEspaco(texto, [TextoNfeSd.RotuloAgendamento]);
            valor = TextoNfeSd.RotuloProtocolo + " " + protocolo;
        }

        if (posicao is not { } espaco) return texto;

        var (inicio, fim) = espaco;
        if (texto[inicio..fim].Trim().Length > 0) return texto;

        var separa = fim < texto.Length && texto[fim] != '\n';
        return texto[..inicio] + " " + valor + (separa ? " " : "") + texto[fim..];
    }

    /// <summary>
    /// Onde comeca e termina o espaco de um rotulo: do fim dele ate o proximo rotulo conhecido,
    /// ou ate o fim da linha. Devolve nulo quando o rotulo nao existe no texto.
    /// </summary>
    /// <summary>
    /// O espaco do primeiro <paramref name="rotulos"/> que existir no texto. Varios porque o mesmo
    /// dado tem rotulo diferente em cada um dos dois modelos de texto do cadastro.
    /// </summary>
    private static (int Inicio, int Fim)? PosicaoDoEspaco(string texto, string[] rotulos)
    {
        (int Inicio, int Tamanho)? alvo = null;
        foreach (var rotulo in rotulos)
            if (Achar(texto, rotulo, 0) is { } achado) { alvo = achado; break; }
        if (alvo is not { } encontrado) return null;

        var inicio = encontrado.Inicio + encontrado.Tamanho;

        var fim = texto.IndexOf('\n', inicio);
        if (fim < 0) fim = texto.Length;

        foreach (var outro in TextoNfeSd.Rotulos)
        {
            // Um rotulo do PROPRIO campo nao delimita o espaco dele.
            if (rotulos.Contains(outro, StringComparer.OrdinalIgnoreCase)) continue;
            // So conta o que estiver entre o inicio do espaco e o fim da linha.
            if (Achar(texto, outro, inicio) is { } seguinte && seguinte.Inicio < fim)
                fim = seguinte.Inicio;
        }

        return (inicio, fim);
    }

    /// <summary>
    /// Onde um rotulo comeca no texto, e QUANTO ele ocupou - que pode diferir do tamanho do
    /// proprio rotulo, porque a comparacao tolera diferenca de espaco em branco.
    ///
    /// A tolerancia existe por um caso real: o rotulo dos envelopes estava escrito
    /// "amostrastestemunhas" e o SAP devolve "amostras testemunhas". O rotulo deixava de ser
    /// reconhecido, o espaco do LACRE passava por cima dele ate o rotulo seguinte, parecia ja
    /// preenchido, e o lacre era descartado sem uma linha de aviso (remessa 80003915, 05/11/2026).
    ///
    /// Um caractere de espaco no rotulo casa com QUALQUER quantidade de espaco no texto, inclusive
    /// nenhuma. Rotulo sem espaco - "Mot.:", "CPF:", "Placas:" - compara exatamente como antes.
    /// </summary>
    private static (int Inicio, int Tamanho)? Achar(string texto, string rotulo, int desde)
    {
        for (var i = Math.Max(desde, 0); i <= texto.Length; i++)
        {
            var tamanho = Casa(texto, i, rotulo);
            if (tamanho >= 0 && !PedacoDeRotuloMaior(texto, i, i + tamanho, rotulo)) return (i, tamanho);
        }
        return null;
    }

    /// <summary>
    /// Se este casamento e, na verdade, o FIM de um rotulo MAIOR que o contem - "Transportadora:"
    /// dentro de "Placa Transportadora:".
    ///
    /// Sem isto o rotulo curto encontra lugar dentro do longo e o dado vai para o campo errado:
    /// na remessa 80003934, em 06/11/2026, a transportadora foi escrita em "Placa
    /// Transportadora:", que espera placa. Conhecer o vizinho nao bastava - ele precisa VENCER a
    /// disputa pela posicao, e quem vence e o mais especifico.
    ///
    /// A comparacao tolera diferenca de espaco (ver <see cref="Casa"/>), entao o rotulo maior nao
    /// comeca num ponto previsivel: procura-se numa janela atras, e nao numa posicao exata.
    /// </summary>
    private static bool PedacoDeRotuloMaior(string texto, int inicio, int fim, string rotulo)
    {
        foreach (var maior in TextoNfeSd.Rotulos)
        {
            if (maior.Length <= rotulo.Length) continue;
            if (!maior.EndsWith(rotulo, StringComparison.OrdinalIgnoreCase)) continue;

            var limite = Math.Max(0, inicio - maior.Length - 8);
            for (var j = inicio - 1; j >= limite; j--)
            {
                var tamanho = Casa(texto, j, maior);
                if (tamanho >= 0 && j + tamanho == fim) return true;
            }
        }
        return false;
    }

    /// <summary>
    /// Quantos caracteres do texto o rotulo ocupa a partir de <paramref name="inicio"/>, ou -1
    /// quando nao casa.
    /// </summary>
    private static int Casa(string texto, int inicio, string rotulo)
    {
        var t = inicio;
        foreach (var c in rotulo)
        {
            if (char.IsWhiteSpace(c))
            {
                while (t < texto.Length && char.IsWhiteSpace(texto[t])) t++;
                continue;
            }
            // Sem distinguir caixa: um modelo escreve "LACRES:" e o outro "Lacres:", e sao o
            // mesmo rotulo. Decisao do operador em 05/11/2026.
            if (t >= texto.Length || char.ToUpperInvariant(texto[t]) != char.ToUpperInvariant(c))
                return -1;
            t++;
        }
        return t - inicio;
    }

    /// <summary>
    /// O funil por onde passa TODO valor que escrevemos no texto - nos dois caminhos, o do espaco
    /// pronto da ordem e o da linha ao fim. Apara o branco e devolve nulo quando nao sobra nada.
    /// </summary>
    /// <remarks>
    /// <para>
    /// CAIXA ALTA desde 04/12/2026, a pedido do operador. Vale inclusive para o que vem da
    /// "Observacao" do Guardian, que e texto livre: digitado "Lacre", vai "LACRE". Era o ponto do
    /// pedido - o rotulo do lacre agora e o que o operador digita, e ele precisa sair uniforme na
    /// nota, nao do jeito que cada um escreveu na balanca.
    /// </para>
    /// <para>
    /// INVARIANTE, e nao a cultura corrente: o processo roda como servico no Linux, e a conversao
    /// de caixa dependente de cultura muda letra conforme o idioma do sistema - o "i" turco e o
    /// caso classico. A nota nao pode sair diferente porque a locale do servidor mudou.
    /// </para>
    /// <para>
    /// SO O QUE E NOSSO. O texto que veio da ordem nao passa por aqui e continua como o negocio o
    /// escreveu: regra 1 da composicao. Passar o documento inteiro por caixa alta reescreveria
    /// vendedor, contrato e laudo - e "nada do texto existente e removido ou reescrito" e a regra
    /// que impede o PATCH do passo 5 de estragar a nota.
    /// </para>
    /// </remarks>
    private static string? Limpar(string? valor)
    {
        var limpo = valor?.Trim();
        return string.IsNullOrEmpty(limpo) ? null : limpo.ToUpperInvariant();
    }

    /// <summary>
    /// Le o texto atual da resposta de to_DeliveryDocumentText, escolhendo a entrada do elemento
    /// ZNFE em portugues. Outro elemento nao serve: cada um vai para um lugar da NF-e.
    /// </summary>
    public static TextoNfeSdAtual LerTextoAtual(string? corpo)
    {
        if (string.IsNullOrWhiteSpace(corpo)) return new(null, null);
        try
        {
            using var doc = JsonDocument.Parse(corpo);
            var raiz = doc.RootElement;
            if (raiz.ValueKind == JsonValueKind.Object && raiz.TryGetProperty("d", out var d)) raiz = d;
            var lista = raiz.ValueKind == JsonValueKind.Object && raiz.TryGetProperty("results", out var r)
                ? r : raiz;
            if (lista.ValueKind != JsonValueKind.Array) return new(null, null);

            foreach (var item in lista.EnumerateArray())
            {
                if (Texto(item, "TextElement") != TextoNfeSd.Elemento) continue;
                if (Texto(item, "Language") is string idioma
                    && !idioma.Equals(TextoNfeSd.Idioma, StringComparison.OrdinalIgnoreCase)) continue;
                // Texto existente e vazio sao coisas diferentes de texto inexistente; "" conta
                // como existente, e o PATCH e que vale, nao o POST.
                var valor = item.TryGetProperty("TextElementText", out var t)
                    && t.ValueKind == JsonValueKind.String ? t.GetString() ?? "" : "";
                return new(valor, Etag(item));
            }
            return new(null, null);
        }
        catch (JsonException) { return new(null, null); }
    }

    /// <summary>
    /// Tira do documento que o Guardian enviou o que a balanca tem a acrescentar. O lacre vem em
    /// campo adicional; placa, motorista e CPF vem na raiz. Nada e inventado: o que nao estiver
    /// no documento fica nulo e simplesmente nao entra no texto.
    /// </summary>
    public static ComplementoTextoNfeSd LerComplemento(string? payloadJson)
    {
        if (string.IsNullOrWhiteSpace(payloadJson)) return new();
        try
        {
            // O MESMO saneamento da admissao, porque o que se guarda em PayloadJson e o documento
            // ORIGINAL - a evidencia do que chegou. Sem isto, a observacao com Enter cru faria o
            // parse falhar aqui, e o catch abaixo devolveria complemento VAZIO: a nota sairia sem
            // lacre, sem placa e sem motorista, sem uma linha de aviso.
            using var doc = JsonDocument.Parse(JsonDoGuardian.Sanear(payloadJson));
            var raiz = doc.RootElement;
            if (raiz.ValueKind != JsonValueKind.Object) return new();
            var lacres = LacresPorTipo(raiz);
            return new(
                Lacre: lacres.Carga,
                Testemunha: lacres.Testemunha,
                Placa: Texto(raiz, "Placa"),
                Motorista: Texto(raiz, "NomeMotorista"),
                Cpf: Texto(raiz, "CpfMotorista"),
                // Carreta e transportadora chegam na RAIZ, por nome. Nao ha numero reservado para
                // elas: os que havia (1010, 1011) chegaram a ser reservados e foram abandonados.
                PlacaCarreta: Complemento(raiz, numero: -1, NomesCarreta),
                TransportadoraCodigo: Complemento(raiz, numero: -1, NomesTransportadoraCodigo),
                TransportadoraNome: Complemento(raiz, numero: -1, NomesTransportadoraNome));
        }
        catch (JsonException) { return new(); }
    }

    // ------------------------------------------------------------------------------------------
    // O CONTRATO COM O GUARDIAN, para os tres dados que ele passara a enviar.
    //
    // Em 05/11/2026 ficou provado, no banco, que a devolutiva trazia APENAS os campos adicionais
    // 1003 (ordem) e 1009 (linha) - nenhum lacre, transportadora ou carreta, em nenhuma pesagem, e
    // com "Observacao" vazia em todas. Nao era defeito de leitura: o dado nao vinha.
    //
    // Como o operador vai acrescenta-los do lado do Guardian, estas listas deixam de ser palpite e
    // passam a ser CONTRATO: e isto que o FugaTES le, e basta o Guardian mandar em qualquer uma
    // das formas. Cada dado e procurado em tres lugares, nesta ordem:
    //
    //   1. campo adicional pelo NUMERO reservado (a forma preferida - e como 1003 e 1009 chegam);
    //   2. campo adicional pelo NOME, para quando o Guardian nomear em vez de numerar;
    //   3. chave solta na raiz, como ja acontece com Placa, NomeMotorista e CpfMotorista.
    //
    // Nada e truncado em lugar nenhum: o valor vai para o texto como veio ("nao precisa limitar a
    // quantidade de caracteres" - o operador, 05/11/2026).
    // ------------------------------------------------------------------------------------------

    private static readonly string[] NomesLacre = ["Lacre", "Lacres", "NumeroLacre"];

    private static readonly string[] NomesCarreta =
        ["PlacaCarreta", "PlacaReboque", "PlacaSemiReboque", "PlacaVagao", "PlacaCarretaVagao",
         "Placa da Carreta", "Placa Carreta", "Placa da Carreta / Vagao", "Placa da Carreta / Vagão"];

    // O Guardian manda transportadora em DOIS campos, e o operador quer os dois no texto
    // (05/11/2026): "14300001 - Transporte Jabuti". Por isso duas listas, e nao uma.
    private static readonly string[] NomesTransportadoraCodigo =
        ["IdTransportadora", "CodigoTransportadora"];

    private static readonly string[] NomesTransportadoraNome =
        ["NomeTransportadora", "RazaoSocialTransportadora", "Transportadora", "Transportador"];

    /// <summary>
    /// Os lacres da pesagem, SEPARADOS POR TIPO: os da carga e os dos envelopes das amostras
    /// testemunhas. Testemunha tambem e lacre - muda a nomenclatura, nao a natureza -, e a nota
    /// tem um espaco proprio para cada um (ver <see cref="TextoNfeSd.RotuloTestemunha"/>).
    ///
    /// A FONTE E A "Observacao" - decisao do operador em 05/11/2026. Antes disso os lacres eram
    /// procurados nos campos adicionais 1006 e 1010 a 1013; esses numeros sairam de cena porque
    /// o Guardian passou a trazer os lacres na observacao, e foi la que eles de fato apareceram.
    ///
    /// A QUEBRA DE LINHA E O QUE DIZ QUAL E QUAL, e e deliberada: o Guardian nao tem campo
    /// separado para os dois tipos, entao o operador pede ao usuario da balanca que de um Enter
    /// entre eles. PRIMEIRA linha e lacre de carga, da SEGUNDA em diante e testemunha.
    ///
    /// Em 05/11/2026 esta leitura JUNTAVA as duas linhas num "Lacres:" so - eu tinha lido a
    /// quebra como ruido de digitacao, e era o contrario: era a unica informacao que distinguia
    /// os dois tipos. A nota saia com os lacres das testemunhas no campo dos lacres de carga.
    ///
    /// Da terceira linha em diante tudo vai para testemunha, junto com a segunda. Nao e um
    /// formato previsto - sao duas linhas -, mas descartar perderia lacre em silencio, que e
    /// exatamente o que este codigo inteiro existe para evitar.
    ///
    /// EU LEVANTEI A RESSALVA E ELA FOI MANTIDA: "Observacao" e campo de TEXTO LIVRE. O que
    /// alguem digitar nela vai para a NF-e como lacre - nao ha como este codigo distinguir um
    /// lacre de um recado. Nao filtramos por formato de proposito: filtrar descartaria lacre que
    /// nao parecesse numero.
    ///
    /// Os nomes (Lacre, Lacres, NumeroLacre) continuam valendo, em campo adicional e na raiz, e
    /// alimentam o lacre de CARGA: sao a forma antiga, anterior aos dois tipos.
    ///
    /// Dentro de uma linha, virgula, ponto-e-virgula, barra e espaco NAO separam - o valor passa
    /// como veio. Isso e deliberado e anterior a esta mudanca.
    ///
    /// Linha zerada ou em branco some, a pedido do operador; valor repetido entra uma vez so
    /// DENTRO DO SEU TIPO, porque o mesmo lacre digitado duas vezes e erro de digitacao na
    /// balanca. Entre tipos nao se compara: um numero igual nos dois e coincidencia entre coisas
    /// diferentes, e apagar um deles esconderia dado.
    /// </summary>
    private static (string? Carga, string? Testemunha) LacresPorTipo(JsonElement raiz)
    {
        var carga = new List<string>();
        var testemunha = new List<string>();

        static void Juntar(List<string> destino, string? valor)
        {
            if (SemZero(valor) is not string limpo) return;
            if (!destino.Contains(limpo, StringComparer.OrdinalIgnoreCase)) destino.Add(limpo);
        }

        var observacao = Texto(raiz, "Observacao") ?? Texto(raiz, "observacao") ?? Texto(raiz, "Observação");
        if (observacao is not null)
        {
            // Linhas em branco somem antes da contagem: um CRLF nao pode empurrar a testemunha
            // para a terceira posicao, e uma linha vazia no meio nao pode trocar os tipos.
            var linhas = observacao
                .Split(SeparadoresLacre, StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                .Where(l => SemZero(l) is not null)
                .ToArray();

            if (linhas.Length > 0) Juntar(carga, linhas[0]);
            foreach (var linha in linhas.Skip(1)) Juntar(testemunha, linha);
        }

        foreach (var nome in NomesLacre) Juntar(carga, CampoAdicionalPorNome(raiz, nome));
        foreach (var nome in NomesLacre) Juntar(carga, Texto(raiz, nome));

        return (Unir(carga), Unir(testemunha));

        static string? Unir(List<string> valores)
            => valores.Count == 0 ? null : string.Join(", ", valores);
    }

    /// <summary>
    /// O que separa uma linha de lacres da seguinte. "\r\n" nao precisa estar aqui: separado em
    /// "\r" e "\n", um CRLF so produz um pedaco vazio no meio, que e descartado.
    /// </summary>
    private static readonly char[] SeparadoresLacre = ['\r', '\n'];

    /// <summary>
    /// Um dado do complemento, procurado nas tres formas do contrato acima. A primeira que
    /// responder vence; nao achar devolve nulo, e nulo apenas nao entra no texto.
    /// </summary>
    /// <summary>
    /// Nomes pelos quais a referencia do protocolo pode voltar do Guardian.
    /// </summary>
    private static readonly string[] NomesReferencia =
        ["NumeroReferencia", "numeroReferencia", "NumeroDeReferencia", "Referencia",
         "NumeroReferência", "Número de Referência", "Numero de Referencia"];

    /// <summary>
    /// O PEDIDO DO CLIENTE, extraido da REFERENCIA que nos mesmos montamos.
    /// </summary>
    /// <remarks>
    /// <para>
    /// A referencia do protocolo e "OV" + ordem + "-" + linha + "-" + pedido do cliente (ver
    /// <see cref="MapeadorProtocoloSd.Referencia"/>), e e ela que volta na devolutiva - o operador
    /// mostrou isso na tela do Guardian em 02/12/2026: "OV216-10-TESTE MICHAEL", onde so a ultima
    /// parte e o pedido. Entao o dado ja esta na nossa mao, e nao precisa de leitura no SAP nem de
    /// coluna nova no banco.
    /// </para>
    /// <para>
    /// O PREFIXO E RECONSTRUIDO, e a referencia NAO e quebrada em hifens: o pedido do cliente e
    /// texto livre e pode conter hifen ("OV216-10-NF-1234" tem quatro partes, e o pedido e
    /// "NF-1234"). Tirando o prefixo conhecido, o que sobra e o pedido inteiro, qualquer que seja
    /// a forma dele.
    /// </para>
    /// <para>
    /// SEM ORDEM E LINHA EM MAOS, cai na forma generica - "OV", ate o segundo hifen, e o resto e o
    /// pedido. E menos seguro que o prefixo reconstruido, e por isso e so o plano B.
    /// </para>
    /// <para>
    /// Referencia que para na linha ("OV216-10") NAO tem pedido: ou a ordem nao trazia, ou ele nao
    /// coube nos 33 caracteres do Guardian. Nos dois casos o certo e devolver nulo e deixar o
    /// espaco da nota em branco - inventar ali seria pior do que o branco.
    /// </para>
    /// </remarks>
    public static string? PedidoDoClienteNaReferencia(string? payloadJson, string? ordem, string? linha)
    {
        if (string.IsNullOrWhiteSpace(payloadJson)) return null;

        string? referencia;
        try
        {
            using var doc = JsonDocument.Parse(JsonDoGuardian.Sanear(payloadJson));
            if (doc.RootElement.ValueKind != JsonValueKind.Object) return null;
            referencia = Complemento(doc.RootElement, numero: -1, NomesReferencia);
        }
        catch (JsonException) { return null; }

        return PedidoDoClienteNaReferenciaTexto(referencia, ordem, linha);
    }

    /// <summary>A extracao em si, separada para poder ser conferida sem montar um payload.</summary>
    public static string? PedidoDoClienteNaReferenciaTexto(string? referencia, string? ordem, string? linha)
    {
        var texto = Limpar(referencia);
        if (texto is null) return null;

        var ordemLimpa = Limpar(ordem);
        var linhaLimpa = Limpar(linha);
        if (ordemLimpa is not null && linhaLimpa is not null)
        {
            var prefixo = "OV" + ordemLimpa + "-" + linhaLimpa + "-";
            if (texto.StartsWith(prefixo, StringComparison.OrdinalIgnoreCase))
                return Limpar(texto[prefixo.Length..]);
        }

        // Plano B: o formato, sem conferir de qual linha ele fala.
        if (!texto.StartsWith("OV", StringComparison.OrdinalIgnoreCase)) return null;
        var primeiro = texto.IndexOf('-');
        if (primeiro < 0) return null;
        var segundo = texto.IndexOf('-', primeiro + 1);
        return segundo < 0 ? null : Limpar(texto[(segundo + 1)..]);
    }

    private static string? Complemento(JsonElement raiz, int numero, string[] nomes)
    {
        if (SemZero(CampoAdicionalPorNumero(raiz, numero)) is string porNumero) return porNumero;
        foreach (var nome in nomes)
            if (SemZero(CampoAdicionalPorNome(raiz, nome)) is string porNome) return porNome;
        foreach (var nome in nomes)
            if (SemZero(Texto(raiz, nome)) is string naRaiz) return naRaiz;
        return null;
    }

    /// <summary>
    /// ZERO NAO E DADO. O protocolo que enviamos preenche os campos adicionais que nao se aplicam
    /// com "0" (<c>CamposProtocoloSd.NaoSeAplica</c>) - inclusive o 1006 do lacre, que no envio
    /// ainda nao existe. Se o Guardian devolver esse campo sem ninguem ter digitado nada, ele volta
    /// como "0", e sem este corte a NF-e sairia com "Lacres: 0" impresso.
    ///
    /// E a mesma licao que custou caro em 03/11/2026, quando zeros nos campos 1003 e 1009 viraram
    /// a ordem de venda "0/0" e gravaram pesagens correlacionadas com uma ordem que nao existe.
    /// </summary>
    private static string? SemZero(string? valor)
    {
        var limpo = valor?.Trim();
        if (string.IsNullOrEmpty(limpo)) return null;
        return limpo.All(c => c == '0') ? null : limpo;
    }

    /// <summary>
    /// A lista de campos adicionais da devolutiva.
    ///
    /// O NOME DELA E "CamposAdicionais", com C maiusculo - conferido no payload real em
    /// 05/11/2026. Ate aqui o codigo procurava "camposAdicionais", e TryGetProperty diferencia
    /// maiusculas: a lista nunca era encontrada e o lacre nunca entrava no texto, mesmo quando
    /// viesse. As duas grafias sao aceitas porque o protocolo que ENVIAMOS usa a minuscula, e um
    /// leitor que so entende uma das duas quebra no dia em que a outra aparecer.
    /// </summary>
    private static JsonElement? Lista(JsonElement raiz)
    {
        foreach (var nome in new[] { "CamposAdicionais", "camposAdicionais" })
            if (raiz.TryGetProperty(nome, out var lista) && lista.ValueKind == JsonValueKind.Array)
                return lista;
        return null;
    }

    /// <summary>
    /// Valor do campo adicional com este numero. As chaves internas sao minusculas - "numero" e
    /// "valor" -, conferido no mesmo payload; o numero chega como numero JSON, nao como texto.
    /// </summary>
    private static string? CampoAdicionalPorNumero(JsonElement raiz, int numero)
    {
        // Negativo significa "este dado nao tem numero reservado" - e o caso do codigo da
        // transportadora, que so chega por chave propria. Explicito para nao parecer descuido.
        if (numero < 0) return null;
        if (Lista(raiz) is not { } lista) return null;
        foreach (var campo in lista.EnumerateArray())
        {
            if (campo.ValueKind != JsonValueKind.Object) continue;
            if (!campo.TryGetProperty("numero", out var n) && !campo.TryGetProperty("Numero", out n))
                continue;
            var bate = n.ValueKind switch
            {
                JsonValueKind.Number => n.TryGetInt32(out var v) && v == numero,
                JsonValueKind.String => int.TryParse(n.GetString(), out var v) && v == numero,
                _ => false
            };
            if (bate && Valor(campo) is string texto) return texto;
        }
        return null;
    }

    private static string? CampoAdicionalPorNome(JsonElement raiz, string nome)
    {
        if (Lista(raiz) is not { } lista) return null;
        foreach (var campo in lista.EnumerateArray())
        {
            if (campo.ValueKind != JsonValueKind.Object) continue;
            var achado = Texto(campo, "nome") ?? Texto(campo, "Nome");
            if (achado is not null && achado.Equals(nome, StringComparison.OrdinalIgnoreCase)
                && Valor(campo) is string texto) return texto;
        }
        return null;
    }

    private static string? Valor(JsonElement campo) => Texto(campo, "valor") ?? Texto(campo, "Valor");

    private static string? Etag(JsonElement item)
        => item.TryGetProperty("__metadata", out var meta) && meta.ValueKind == JsonValueKind.Object
            ? Texto(meta, "etag") : null;

    private static string? Texto(JsonElement objeto, string nome)
        => objeto.ValueKind == JsonValueKind.Object && objeto.TryGetProperty(nome, out var v)
            && v.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(v.GetString())
                ? v.GetString()!.Trim() : null;
}
