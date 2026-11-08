using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Modelos.Sd;

namespace FugaTES.Aplicacao.Servicos.Sd;

/// <summary>
/// Cadastro do Guardian conhecido por este processo: os codigos de PESSOA e de item que o
/// operador ja criou la. "Emissores" aqui e o nome do campo no Guardian, e desde 04/11/2026 o
/// valor conferido e o do recebedor da mercadoria - ver MapeadorProtocoloSd.Montar.
///
/// Existe porque o Guardian recusa o POST quando o emissor ou o item nao existem, e uma recusa no
/// envio e cara: ela custa uma ida a rede e chega como erro generico. Conferir antes transforma
/// isso em um motivo legivel na tela, com o codigo exato que falta cadastrar.
///
/// Deliberadamente NAO usa a consulta SOAP ConsultaPessoa: ela devolveu "nao existe" para emissores
/// que comprovadamente existiam (20000051 e 20000184), e uma verificacao que erra para o lado da
/// ausencia bloquearia linhas boas.
/// </summary>
public sealed record CadastroGuardianConhecido(
    IReadOnlyCollection<string> Emissores, IReadOnlyCollection<string> Itens)
{
    /// <summary>Vazio significa "nao sei": a conferencia nao acontece e a decisao fica com o Guardian.</summary>
    public static readonly CadastroGuardianConhecido Desconhecido = new([], []);

    public bool ConfereEmissor => Emissores.Count > 0;
    public bool ConfereItem => Itens.Count > 0;
    public bool TemEmissor(string codigo) => Emissores.Contains(codigo, StringComparer.Ordinal);
    public bool TemItem(string codigo) => Itens.Contains(codigo, StringComparer.Ordinal);
}

/// <summary>
/// Monta o protocolo de pre-cadastro SD a partir de UMA linha de ordem de venda.
///
/// Um protocolo por linha: duas linhas da mesma ordem com o mesmo material geram dois protocolos,
/// distinguidos pelo campo 1009. O material nao desempata nada; a linha sim.
/// </summary>
public static class MapeadorProtocoloSd
{
    /// <summary>
    /// camelCase, como o Guardian espera. Publico de proposito: a previsualizacao na tela e o
    /// envio tem de serializar pelo MESMO caminho, senao o operador confere um JSON e outro sai.
    /// </summary>
    public static readonly System.Text.Json.JsonSerializerOptions JsonOpcoes =
        new(System.Text.Json.JsonSerializerDefaults.Web);

    public static string Serializar(ProtocoloPreCadastroSdRequest pedido)
        => System.Text.Json.JsonSerializer.Serialize(pedido, JsonOpcoes);

    /// <param name="ambiente">
    /// O nome do ambiente deste processo - "DEV110" ou "QAS120" -, que vai no campo adicional
    /// 1006 e e por onde a devolutiva do Guardian sabe para qual ambiente responder.
    ///
    /// E OBRIGATORIO de proposito, e nao um opcional com DEV110 por padrao: esquecer de passar
    /// seria um protocolo do QAS120 marcado como DEV, que e exatamente o que este campo existe
    /// para impedir. Melhor quebrar a compilacao de quem esqueceu.
    /// </param>
    public static ProtocoloPreCadastroSdRequest Montar(
        OrdemVendaSdLeitura linha, string urlParaRetorno, string ambiente,
        CadastroGuardianConhecido? cadastro = null)
    {
        ArgumentNullException.ThrowIfNull(linha);
        // Ambiente ausente ou nao aprovado bloqueia a LINHA pelo caminho de sempre, e nao com uma
        // excecao que ninguem pega: os dois sitios do desktop estao dentro de
        // catch(ProtocoloSdBloqueadoException), entao a previa mostra o motivo e o automatico pula.
        var nomeAmbiente = AmbientesBanco.PorNome(ambiente)?.Nome
            ?? throw new ProtocoloSdBloqueadoException("SD_AMBIENTE_NAO_APROVADO",
                "Sem o ambiente deste processo o protocolo nao pode dizer de onde veio, e a devolutiva do Guardian nao saberia para onde responder.");
        cadastro ??= CadastroGuardianConhecido.Desconhecido;

        // http E ACEITO DESDE 07/11/2026, por decisao do operador, e a razao e o destino real.
        //
        // A regra era https, e fazia sentido quando a rota de retorno era o webhook.site - um
        // servico publico, na internet. Hoje o destino e o nginx INTERNO da propria VM
        // (http://192.168.17.40/venda-qas120), que nao tem TLS: a configuracao dele diz "No TLS".
        // Com a regra antiga nenhum protocolo do QAS nascia - toda linha era bloqueada aqui, e
        // isso nao aparecia porque nao havia ordem no client 120 para processar.
        //
        // O callback do ACM ja aceita http e esta em producao no MESMO ingresso
        // (GuardianSet26HttpClient: 'is not ("http" or "https")'). Manter o SD mais estrito que o
        // ACM no mesmo caminho de rede nao protegia nada; so impedia o SD de funcionar.
        //
        // O que continua recusado: credencial embutida, e qualquer coisa que nao seja URL
        // absoluta. A url de retorno vai DENTRO do protocolo e o Guardian a chama depois.
        //
        // http SO PARA A REDE INTERNA, e essa parte nao e zelo: a restricao
        // ck_protocolo_sd_ordem_venda_url_retorno no banco aplica a MESMA regra, e a reserva e
        // gravada ANTES do envio. Aceitar aqui o que o banco recusa nao abre uma porta - faz o
        // motor falhar na reserva (23514) e nao enviar nada, que foi o dia 07/11/2026 inteiro.
        if (!Uri.TryCreate(urlParaRetorno, UriKind.Absolute, out var retorno)
            || retorno.Scheme is not ("http" or "https") || retorno.UserInfo.Length != 0
            || (retorno.Scheme == "http" && !RotasRetornoSd.EhHttpDaRedeInterna(retorno)))
            throw new ProtocoloSdBloqueadoException("SD_URL_RETORNO_INVALIDA",
                "A url de retorno precisa ser absoluta, sem credencial embutida, e https - ou http "
                + "para endereco da rede interna, que e o unico caso em que o banco a aceita.");

        var item = CodigoGuardian(linha.Material, "SD_ITEM_AUSENTE", "material");

        // QUEM vai no protocolo e o RECEBEDOR DA MERCADORIA (funcao WE), nao o emissor da ordem
        // (funcao AG). Decisao do operador em 04/11/2026, depois da ordem 4274: ali os dois sao
        // diferentes, foi o emissor que viajou e estava errado.
        //
        // Faz sentido no processo: quem chega na balanca e quem recebe a mercadoria, e e o
        // cadastro dele que precisa existir no Guardian. Nas ordens em que emissor e recebedor
        // sao a mesma empresa - a maioria - a troca nao muda nada, e foi por isso que o erro
        // passou despercebido ate aparecer uma ordem em que eles diferem.
        //
        // O campo do Guardian continua se chamando "codigoEmissor": o nome e da API deles.
        var recebedor = CodigoGuardian(
            linha.RecebedorMercadoria, "SD_RECEBEDOR_AUSENTE", "recebedor da mercadoria");

        // Conferencia contra o que o operador ja cadastrou. Quando a lista esta vazia nao ha o que
        // conferir, e a decisao continua sendo do Guardian - nunca o contrario, que seria liberar
        // por falta de informacao.
        if (cadastro.ConfereItem && !cadastro.TemItem(item))
            throw new ProtocoloSdBloqueadoException("SD_ITEM_NAO_CADASTRADO",
                $"O item {item} nao consta no Guardian. Cadastre-o antes de criar o protocolo.");
        if (cadastro.ConfereEmissor && !cadastro.TemEmissor(recebedor))
            throw new ProtocoloSdBloqueadoException("SD_RECEBEDOR_NAO_CADASTRADO",
                $"O recebedor {recebedor} nao consta no Guardian. Cadastre-o antes de criar o protocolo.");

        var centro = Obrigatorio(linha.Centro, "SD_CENTRO_AUSENTE", "centro");
        if (!OrdensVendaSdFiltro.CentrosPermitidos.Contains(centro, StringComparer.Ordinal))
            throw new ProtocoloSdBloqueadoException("SD_CENTRO_FORA_DO_FLUXO",
                $"O centro {centro} nao pertence ao fluxo SD.");

        var ordem = CodigoGuardian(linha.CodigoOrdemVenda, "SD_ORDEM_AUSENTE", "ordem de venda");
        var item_linha = CodigoGuardian(linha.LinhaItem, "SD_LINHA_AUSENTE", "linha da ordem");

        return new ProtocoloPreCadastroSdRequest(
            new ConfiguracaoProtocoloSd(urlParaRetorno),
            new DadosProtocoloPreCadastroSd(
                // Zero sempre: quem numera o protocolo e o Guardian.
                Id: 0,
                CodigoItem: item,
                // Nome do campo e do Guardian; o valor e o recebedor da mercadoria.
                CodigoEmissor: recebedor,
                NumeroReferencia: Referencia(ordem, item_linha, linha.PedidoDoCliente),
                CamposAdicionais:
                [
                    new(CamposProtocoloSd.TipoDocumento, CamposProtocoloSd.Saida),
                    new(CamposProtocoloSd.Centro, centro),
                    new(CamposProtocoloSd.Operacao, CamposProtocoloSd.NaoSeAplica),
                    new(CamposProtocoloSd.OrdemVenda, ordem),
                    new(CamposProtocoloSd.Remessa, CamposProtocoloSd.NaoSeAplica),
                    new(CamposProtocoloSd.PedidoCompra, CamposProtocoloSd.NaoSeAplica),
                    new(CamposProtocoloSd.Ambiente, nomeAmbiente),
                    new(CamposProtocoloSd.Silo, CamposProtocoloSd.NaoSeAplica),
                    new(CamposProtocoloSd.Quadrante, CamposProtocoloSd.NaoSeAplica),
                    new(CamposProtocoloSd.LinhaDaOrdem, item_linha)
                ]));
    }

    /// <summary>
    /// Chave natural da linha, para nao criar o mesmo protocolo duas vezes. Usa os codigos JA
    /// normalizados: comparar a forma do SAP com a do Guardian foi exatamente o defeito que deixou
    /// a guarda de duplicidade do ACM sem efeito.
    /// </summary>
    public static string ChaveNatural(OrdemVendaSdLeitura linha)
    {
        ArgumentNullException.ThrowIfNull(linha);
        return CodigoGuardian(linha.CodigoOrdemVenda, "SD_ORDEM_AUSENTE", "ordem de venda")
            + "/" + CodigoGuardian(linha.LinhaItem, "SD_LINHA_AUSENTE", "linha da ordem");
    }

    /// <summary>
    /// Converte o valor do SAP no codigo do Guardian removendo os zeros a esquerda.
    ///
    /// Regra tirada do cadastro do proprio Guardian, conferido pelo operador em 31/10/2026:
    /// ITM_CODIGO guarda 7000002 e EMS_CODIGO guarda 20000610, enquanto o SAP entrega os mesmos
    /// valores preenchidos com zeros. Nada alem dos zeros e alterado - um codigo que nao seja so
    /// digitos passa inteiro, porque encurtar um codigo alfanumerico seria inventar outro.
    /// </summary>
    public static string Normalizar(string valor)
    {
        ArgumentNullException.ThrowIfNull(valor);
        var limpo = valor.Trim();
        if (!limpo.All(char.IsDigit)) return limpo;
        var semZeros = limpo.TrimStart('0');
        // Um codigo que e so zeros nao vira vazio: vale "0".
        return semZeros.Length == 0 ? "0" : semZeros;
    }

    /// <summary>
    /// Referencia do protocolo: "OV" + ordem + "-" + linha + "-" + pedido do cliente.
    /// Formato combinado com o operador em 04/11/2026 - exemplo: OV4274-10-49580.
    ///
    /// Sem pedido do cliente a referencia PARA na linha ("OV4274-10"), em vez de terminar num
    /// hifen solto: nem toda ordem traz o pedido, e "OV4274-10-" na balanca parece dado perdido.
    ///
    /// Ordem e linha ja vem normalizadas, sem os zeros do SAP - a referencia mostra o que o
    /// operador le na tela do SAP, nao "OV0000004274-000010".
    ///
    /// CABE EM 33 CARACTERES, e nao por estimativa: em 08/11/2026 a ordem 17/10 foi recusada com
    /// {"NumeroReferencia":["O campo deve ter no maximo 33 caracteres."]}. O limite e do Guardian.
    ///
    /// Quando nao cabe, o PEDIDO DO CLIENTE SAI e a referencia para na linha. Cortar o pedido no
    /// meio seria pior: na balanca, "4800878" parece um pedido de verdade e nao e, e ninguem tem
    /// como saber que falta um pedaco. Sem ele a referencia continua correta e identifica a linha
    /// sozinha - e e a mesma regra que ja vale para ordem que nao traz pedido.
    /// </summary>
    public const int MaxNumeroReferencia = 33;

    public static string Referencia(string ordem, string linha, string? pedidoDoCliente)
    {
        var baseRef = "OV" + ordem + "-" + linha;
        // A base sozinha nao cabendo seria ordem ou linha fora de forma, nao pedido comprido:
        // enviar assim e recusa certa do Guardian, e e melhor parar aqui com o motivo nomeado.
        if (baseRef.Length > MaxNumeroReferencia)
            throw new ProtocoloSdBloqueadoException("SD_REFERENCIA_LONGA",
                $"A referencia \"{baseRef}\" passa de {MaxNumeroReferencia} caracteres sem o pedido "
                + "do cliente; o Guardian nao a aceita.");

        var pedido = pedidoDoCliente?.Trim();
        if (string.IsNullOrEmpty(pedido)) return baseRef;
        var completa = baseRef + "-" + pedido;
        return completa.Length <= MaxNumeroReferencia ? completa : baseRef;
    }

    private static string CodigoGuardian(string? valor, string codigo, string campo)
        => Normalizar(Obrigatorio(valor, codigo, campo));

    private static string Obrigatorio(string? valor, string codigo, string campo)
        => string.IsNullOrWhiteSpace(valor)
            ? throw new ProtocoloSdBloqueadoException(codigo, $"A linha nao traz {campo}.")
            : valor.Trim();
}
