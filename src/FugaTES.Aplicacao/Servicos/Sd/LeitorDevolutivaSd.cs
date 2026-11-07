using FugaTES.Aplicacao.Configuracao;
using System.Globalization;
using System.Text.Json;
using FugaTES.Aplicacao.Modelos.Sd;

namespace FugaTES.Aplicacao.Servicos.Sd;

/// <summary>
/// Le o POST que o Guardian envia depois da pesagem, no fluxo de venda.
///
/// O formato do corpo e o mesmo ja recebido do Toledo no fluxo de recebimento. O que muda e a
/// CORRELACAO: a venda precisa saber a qual ordem e linha a pesagem pertence, e isso vem dos
/// campos adicionais 1003 (OrdemVendas) e 1009 (SD_ItDocV) - os mesmos que gravamos no protocolo.
/// O recebimento nao precisava deles, e por isso o exemplo daquele fluxo nao os traz.
///
/// Ate termos um retorno real do SD em maos, a busca aceita as formas plausiveis: por NUMERO do
/// campo (1003/1009) e por NOME (OrdemVendas/SD_ItDocV e variantes), em colecao de campos
/// adicionais ou soltos na raiz. O que NAO se faz e adivinhar: sem achar a chave, a devolutiva e
/// aceita e guardada, mas marcada SEM CORRELACAO - correlacionar por aproximacao (parceiro, centro
/// e data) acerta no teste e erra em producao quando ha duas ordens do mesmo cliente no dia.
/// </summary>
public static class LeitorDevolutivaSd
{
    public const int CampoOrdemVenda = CamposProtocoloSd.OrdemVenda;   // 1003
    public const int CampoLinhaOrdem = CamposProtocoloSd.LinhaDaOrdem; // 1009
    public const int CampoAmbiente = CamposProtocoloSd.Ambiente;      // 1006

    private static readonly string[] NomesOrdem =
        ["OrdemVendas", "OrdemVenda", "OrdemDeVendas", "SD_DocV", "ReferenceSDDocument"];
    private static readonly string[] NomesLinha =
        ["SD_ItDocV", "ItemDocV", "LinhaOrdem", "LinhaDaOrdem", "ReferenceSDDocumentItem"];

    /// <summary>
    /// Formatos de data aceitos. O Guardian manda em DOIS deles, conforme o caminho:
    ///
    ///   automatico : "11/2/2026 1:03:39 PM"   - mes/dia, sem zero a esquerda, com AM/PM
    ///   manual     : "02/11/2026 09:12:39"    - dia/mes, com zero a esquerda, 24 horas
    ///
    /// "11/2/2026" e "02/11/2026" sao a MESMA data (2 de novembro) escritas em convencoes opostas.
    /// O que desfaz a ambiguidade e o relogio: onde ha AM/PM, a ordem e mes/dia; onde o relogio e
    /// de 24 horas, a ordem e dia/mes. Por isso cada forma aparece so com o seu tipo de hora, e
    /// nao em todas as combinacoes - juntar as duas faria "03/04/2026 10:00:00" virar 3 de abril
    /// ou 4 de marco conforme a ordem da lista, em silencio.
    ///
    /// "M" e "d" aceitam um ou dois digitos na leitura; "MM" e "dd" exigem dois. Era essa a falha
    /// de 02/11/2026: a pesagem 0020340 veio com dia "2" e nenhum formato casava.
    /// </summary>
    private static readonly string[] FormatosData =
    [
        "M/d/yyyy h:mm:ss tt", "M/d/yyyy hh:mm:ss tt",
        "d/M/yyyy H:mm:ss", "d/M/yyyy HH:mm:ss",
        "yyyy-MM-ddTHH:mm:ss"
    ];

    public static DevolutivaPesagemSd Ler(string corpoJson)
    {
        if (string.IsNullOrWhiteSpace(corpoJson))
            throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_VAZIA", "O corpo da requisição está vazio.");

        JsonDocument doc;
        // Saneado, nao confiado: so caractere de controle dentro de string e escapado, e o resto
        // do documento continua tendo de ser JSON valido. Ver JsonDoGuardian.
        try { doc = JsonDocument.Parse(JsonDoGuardian.Sanear(corpoJson)); }
        catch (JsonException erro)
        { throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_JSON_INVALIDO", erro.Message); }

        using (doc)
        {
            var raiz = doc.RootElement;
            if (raiz.ValueKind != JsonValueKind.Object)
                throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_JSON_INVALIDO", "O corpo não é um objeto.");

            var id = Obrigatorio(raiz, "IdPesagem");

            // PRIMEIRO "e nossa?", DEPOIS "esta completa?". A ordem nao e estilo.
            //
            // O Guardian manda a MESMA finalizacao para as duas rotas, e o modelo tira o tipo e o
            // centro de campos adicionais que QUEM CRIOU O PRE-CADASTRO gravou. O SD grava 1000
            // (tipo) e 1001 (centro); o ACM grava 1000, 1002 e 1003 - NAO grava o 1001. Logo, numa
            // pesagem do ACM o "Centro" chega VAZIO.
            //
            // Ate 06/11/2026 o centro era exigido ANTES do tipo: a pesagem do ACM morria em
            // CAMPO_AUSENTE, 400, e o Guardian reenviava para sempre um documento que esta certo e
            // so nao e nosso. A verificacao de tipo e a de contrato nem chegavam a rodar.
            //
            // Exigir campo de um documento que nao vamos processar e cobrar completude de quem nao
            // nos deve nada. Primeiro se decide o dono; completude so vale para o que e nosso.
            var tipo = Texto(raiz, "TipoPesagem");

            // Sem tipo nenhum: a pesagem nao nasceu de pre-cadastro nenhum - nem SD, nem ACM -,
            // porque nos SEMPRE gravamos "S" no 1000. Nao e documento errado, e documento alheio.
            // Decidido pelo operador em 06/11/2026: responde 200 e deixa linha no journal.
            if (tipo is null)
                throw new DevolutivaSdInvalidaException(DevolutivaSdCodigos.TipoAusente,
                    "TipoPesagem não veio preenchido: a pesagem não tem pré-cadastro do SD.", id);

            // Venda e saida. Aceitar "E" aqui faria uma pesagem de recebimento virar remessa.
            //
            // Leva o IdPesagem junto: esta recusa em particular NAO e erro do documento - e uma
            // pesagem de recebimento que o Guardian mandou para as duas rotas -, e quem a recebe
            // responde 200 e precisa dizer de qual pesagem esta falando. Ver DevolutivaSdCodigos.
            if (!string.Equals(tipo, CamposProtocoloSd.Saida, StringComparison.OrdinalIgnoreCase))
                throw new DevolutivaSdInvalidaException(DevolutivaSdCodigos.TipoNaoEhSaida,
                    $"TipoPesagem '{tipo}' não pertence ao fluxo de venda.", id);

            // Daqui para baixo a pesagem E nossa, e a exigencia de completude vale inteira.
            var centro = Obrigatorio(raiz, "Centro");

            if (!DateTime.TryParseExact(Obrigatorio(raiz, "DataPesagem"), FormatosData,
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out var data))
                throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_DATA_INVALIDA",
                    "DataPesagem fora dos formatos conhecidos.");
            // O wire nao tem fuso. Preserva a hora local como veio, sem inventar UTC.
            data = DateTime.SpecifyKind(data, DateTimeKind.Unspecified);

            var bruto = Decimal(raiz, "PesoBruto");
            var tara = Decimal(raiz, "PesoTara");
            // O liquido vem pronto; nao e recalculado a partir de bruto e tara porque o desconto
            // de qualidade ja esta aplicado nele pela balanca.
            var liquido = Decimal(raiz, "PesoAposDesconto");

            var (ordem, linha) = Correlacao(raiz);

            return new DevolutivaPesagemSd(
                IdPesagem: id, Centro: centro, TipoPesagem: tipo.ToUpperInvariant(), DataPesagem: data,
                PesoBruto: bruto, PesoTara: tara, PesoLiquido: liquido,
                OrdemVenda: ordem, LinhaOrdem: linha,
                Placa: Texto(raiz, "Placa"), NomeMotorista: Texto(raiz, "NomeMotorista"),
                PayloadJson: corpoJson)
            { ContratoAcm = ContratoAcm(raiz), Ambiente = Ambiente(raiz) };
        }
    }

    /// <summary>
    /// O ambiente declarado pelo protocolo, do campo adicional 1006. Nulo quando nao veio.
    ///
    /// Le pelo MESMO caminho da ordem e da linha - o array camposAdicionais, por numero -, porque
    /// e assim que o Guardian devolve o que nos enviamos. Uma chave solta "Ambiente" dentro de
    /// to_Pesagem nao e lida aqui: ela existe no template da balanca, mas nao e campo numerado.
    /// </summary>
    private static string? Ambiente(JsonElement raiz)
    {
        var valor = PorNumero(CamposAdicionais(raiz).ToArray(), CampoAmbiente);
        return string.IsNullOrWhiteSpace(valor) ? null : valor.Trim();
    }

    /// <summary>
    /// RECUSA UMA DEVOLUTIVA QUE PERTENCE AO OUTRO AMBIENTE.
    ///
    /// O ambiente esperado e o do BANCO em que este receptor escreve - nao um rotulo de
    /// configuracao. A devolutiva tem de pertencer ao ambiente cujos dados vao ser alterados.
    ///
    /// AUSENTE PASSA. O campo 1006 comecou a ser enviado em 07/11/2026; pesagem de protocolo
    /// criado antes volta sem ele, e recusar derrubaria pesagem legitima no DEV110, que esta em
    /// producao. A mudanca e aditiva: o que funciona hoje continua, e o cruzamento passa a ser
    /// impossivel em vez de apenas rotulado.
    ///
    /// VALOR DESCONHECIDO TAMBEM E RECUSA, e nao "ausente": um nome que nao esta entre os
    /// aprovados nao e um ambiente, e tratar como ausente aceitaria qualquer texto.
    /// </summary>
    public static void ExigirAmbiente(DevolutivaPesagemSd devolutiva, AmbienteBanco esperado)
    {
        ArgumentNullException.ThrowIfNull(devolutiva);
        ArgumentNullException.ThrowIfNull(esperado);
        if (devolutiva.Ambiente is null) return;
        var declarado = AmbientesBanco.PorNome(devolutiva.Ambiente);
        if (declarado is null)
            throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_AMBIENTE_DESCONHECIDO",
                "O protocolo declarou um ambiente que nao esta entre os aprovados.");
        if (!string.Equals(declarado.Nome, esperado.Nome, StringComparison.Ordinal))
            throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_AMBIENTE_CRUZADO",
                $"Esta pesagem pertence a {declarado.Nome} e este receptor grava em {esperado.Nome}.");
    }

    /// <summary>
    /// Procura o contrato do ACM, que e o que separa os dois fluxos. Devolve nulo quando a
    /// pesagem e do SD.
    ///
    /// Vazio, ausente e ZERADO sao a mesma coisa: "0", "0000000000" e "   " nao sao contrato.
    /// O Guardian preenche com zeros quando nao ha contrato, e tratar isso como preenchido faria
    /// toda venda ser devolvida como se fosse do ACM.
    ///
    /// Olha item a item: basta UM desdobro com contrato para a pesagem ser do ACM. O contrario -
    /// exigir que todos tenham - deixaria passar a pesagem mista, que e justamente a duvidosa.
    /// </summary>
    public static string? ContratoAcm(JsonElement raiz)
    {
        var itens = Propriedade(raiz, "to_Pesagem");
        if (itens.ValueKind == JsonValueKind.Array)
            foreach (var item in itens.EnumerateArray())
                if (Contrato(item) is { } achado) return achado;
        return Contrato(raiz);

        static string? Contrato(JsonElement no)
        {
            var valor = Propriedade(no, "ContratoACM");
            var texto = valor.ValueKind switch
            {
                JsonValueKind.String => valor.GetString(),
                JsonValueKind.Number => valor.ToString(),
                _ => null
            };
            if (string.IsNullOrWhiteSpace(texto)) return null;
            texto = texto.Trim();
            // So zeros e o mesmo que vazio - e e assim que o Guardian escreve "sem contrato".
            return texto.All(c => c == '0') ? null : texto;
        }
    }

    /// <summary>
    /// Procura ordem e linha. Devolve nulos quando nao encontra - a devolutiva nao e recusada por
    /// isso, so fica sem correlacao, para o operador ver o documento e decidir.
    /// </summary>
    private static (string?, string?) Correlacao(JsonElement raiz)
    {
        var campos = CamposAdicionais(raiz).ToArray();
        var ordem = PorNumero(campos, CampoOrdemVenda) ?? PorNome(campos, NomesOrdem) ?? Primeiro(raiz, NomesOrdem);
        var linha = PorNumero(campos, CampoLinhaOrdem) ?? PorNome(campos, NomesLinha) ?? Primeiro(raiz, NomesLinha);

        var ordemLimpa = Normalizar(ordem);
        var linhaLimpa = Normalizar(linha);
        // Meia correlacao nao e correlacao: com a ordem e sem a linha nao da para montar a chave,
        // e nada pode ser feito com ela. Em 02/11/2026 a pesagem 0020341 chegou com o campo 1009
        // vazio; guardar "ordem 4233, linha nenhuma" violava a regra da tabela - que exige tudo
        // ou nada - e derrubava o receptor com 500.
        //
        // Nada se perde: o documento inteiro e guardado como veio, e a tela o mostra. Quem olhar
        // ve a ordem ali, e decide.
        return ordemLimpa is null || linhaLimpa is null ? (null, null) : (ordemLimpa, linhaLimpa);
    }

    // Aceita camposAdicionais na raiz ou dentro do primeiro item de to_Pesagem, que e onde o
    // Guardian agrupa o que pertence a cada desdobro.
    private static IEnumerable<JsonElement> CamposAdicionais(JsonElement raiz)
    {
        foreach (var caminho in new[] { raiz, Propriedade(raiz, "to_Pesagem") is { } p && p.ValueKind == JsonValueKind.Array
                                                && p.GetArrayLength() > 0 ? p[0] : default })
        {
            if (caminho.ValueKind != JsonValueKind.Object) continue;
            foreach (var nome in new[] { "camposAdicionais", "CamposAdicionais", "to_CamposAdicionais" })
            {
                var lista = Propriedade(caminho, nome);
                if (lista.ValueKind == JsonValueKind.Object) lista = Propriedade(lista, "results");
                if (lista.ValueKind != JsonValueKind.Array) continue;
                foreach (var campo in lista.EnumerateArray()) yield return campo;
            }
        }
    }

    private static string? PorNumero(JsonElement[] campos, int numero)
    {
        foreach (var campo in campos)
        {
            foreach (var chave in new[] { "numero", "Numero", "Campo", "campo" })
            {
                var valor = Propriedade(campo, chave);
                var achou = valor.ValueKind == JsonValueKind.Number && valor.TryGetInt32(out var n) && n == numero
                    || valor.ValueKind == JsonValueKind.String && int.TryParse(valor.GetString(), out var t) && t == numero;
                if (achou) return ValorDoCampo(campo);
            }
        }
        return null;
    }

    private static string? PorNome(JsonElement[] campos, string[] nomes)
    {
        foreach (var campo in campos)
        {
            foreach (var chave in new[] { "nome", "Nome", "Campo", "campo", "Descricao" })
            {
                var valor = Propriedade(campo, chave);
                if (valor.ValueKind == JsonValueKind.String && nomes.Contains(valor.GetString(), StringComparer.OrdinalIgnoreCase))
                    return ValorDoCampo(campo);
            }
        }
        return null;
    }

    private static string? ValorDoCampo(JsonElement campo)
    {
        foreach (var chave in new[] { "valor", "Valor", "ValorAferido", "Conteudo" })
        {
            var valor = Propriedade(campo, chave);
            if (valor.ValueKind == JsonValueKind.String) return valor.GetString();
            if (valor.ValueKind == JsonValueKind.Number) return valor.ToString();
        }
        return null;
    }

    private static string? Primeiro(JsonElement raiz, string[] nomes)
    {
        foreach (var nome in nomes)
        {
            var valor = Propriedade(raiz, nome);
            if (valor.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(valor.GetString()))
                return valor.GetString();
        }
        return null;
    }

    /// <summary>
    /// Mesma normalizacao do protocolo - sem os zeros a esquerda que o SAP preenche - com uma
    /// regra a mais: ZERO NAO E ORDEM.
    ///
    /// O Guardian preenche os campos 1003 e 1009 com zeros quando a pesagem nao tem ordem de
    /// venda, que e o caso de toda pesagem do ACM. <c>MapeadorProtocoloSd.Normalizar</c> tira os
    /// zeros a esquerda e, quando sobra nada, devolve "0" - correto para um codigo, errado para
    /// uma correlacao. Sem este tratamento, "000000/000000" virava a chave "0/0" e a pesagem
    /// entrava como CORRELACIONADA com uma ordem que nao existe.
    ///
    /// Aconteceu duas vezes em 03/11/2026, com as pesagens 0020344 e 0020345, as duas do ACM.
    /// </summary>
    private static string? Normalizar(string? valor)
    {
        if (string.IsNullOrWhiteSpace(valor)) return null;
        var limpo = MapeadorProtocoloSd.Normalizar(valor);
        return limpo == "0" ? null : limpo;
    }

    private static JsonElement Propriedade(JsonElement no, string nome)
        => no.ValueKind == JsonValueKind.Object && no.TryGetProperty(nome, out var v) ? v : default;

    private static string? Texto(JsonElement raiz, string nome)
    {
        var valor = Propriedade(raiz, nome);
        if (valor.ValueKind != JsonValueKind.String) return null;
        var texto = valor.GetString();
        return string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();
    }

    private static string Obrigatorio(JsonElement raiz, string nome)
        => Texto(raiz, nome) ?? throw new DevolutivaSdInvalidaException(
            "SD_DEVOLUTIVA_CAMPO_AUSENTE", $"O campo {nome} não veio preenchido.");

    /// <summary>
    /// Peso vindo como texto, aceitando ponto OU virgula como separador decimal.
    ///
    /// Por que nao basta decimal.TryParse com InvariantCulture, que era o que havia aqui: a
    /// balanca Toledo manda "15000,0", e em InvariantCulture a virgula e separador de MILHAR.
    /// O valor nao era recusado - era aceito como 150000. Dez vezes o peso, em silencio, indo
    /// para a remessa e para a NF-e. Conferido em 01/11/2026 com o payload real do ACM.
    ///
    /// A regra e a MESMA ja usada no caminho do ACM com esta balanca (ToledoPesagemCallbackDto e
    /// ToledoSapODataPayload): virgula e separador decimal, nunca de milhar; separadores
    /// misturados sao recusados em vez de interpretados. "1.234,56" nao vira 1234,56 aqui - vira
    /// recusa, porque adivinhar a intencao de um peso e pior do que pedir que venha sem ambiguidade.
    /// </summary>
    public static bool TentarNumero(string? texto, out decimal numero)
    {
        numero = 0;
        if (string.IsNullOrWhiteSpace(texto)) return false;
        var limpo = texto.Trim().Replace(',', '.');
        if (limpo.Length > 128) return false;
        // Um separador no maximo, so digitos, sinal apenas a frente. O negativo passa por aqui
        // para ser recusado depois com o seu proprio codigo, e nao confundido com "nao e numero".
        if (!FormatoDecimal.IsMatch(limpo)) return false;
        return decimal.TryParse(limpo, NumberStyles.AllowDecimalPoint | NumberStyles.AllowLeadingSign,
            CultureInfo.InvariantCulture, out numero);
    }

    private static readonly System.Text.RegularExpressions.Regex FormatoDecimal =
        new(@"\A-?[0-9]+(?:\.[0-9]+)?\z", System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    private static decimal Decimal(JsonElement raiz, string nome)
    {
        var valor = Propriedade(raiz, nome);
        var texto = valor.ValueKind switch
        {
            JsonValueKind.String => valor.GetString(),
            JsonValueKind.Number => valor.ToString(),
            _ => null
        };
        if (!TentarNumero(texto, out var numero))
            throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_PESO_INVALIDO",
                $"O campo {nome} não é um número: '{texto}'.");
        if (numero < 0)
            throw new DevolutivaSdInvalidaException("SD_DEVOLUTIVA_PESO_NEGATIVO", $"{nome} veio negativo.");
        return numero;
    }
}
