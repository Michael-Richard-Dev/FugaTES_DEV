using FugaTES.Aplicacao.Contratos.Mm;
namespace FugaTES.Aplicacao.Servicos.Mm;

/// <summary>O que a leitura de um protocolo no Guardian devolve, reduzido ao que identifica a linha.</summary>
public sealed record ProtocoloMmLido(long Id,string NumeroReferencia,string Ambiente,string Item,int EstadoProtocolo);

/// <summary>
/// Leitura de UM protocolo, por id. Nao existe consulta por referencia no Guardian - e por isso
/// que o id tem de vir de fora (de uma varredura, ou do operador).
/// </summary>
public interface ILeituraProtocoloMmGuardian
{
    /// <summary>
    /// Devolve null QUANDO O GUARDIAN RESPONDE 404 - isto e, o protocolo nao existe. Qualquer
    /// outra impossibilidade de ler LANCA: 401, 403, 5xx, corpo invalido. A distincao e o ponto.
    /// Consulta que falhou nao e protocolo ausente, e tratar as duas como a mesma coisa autoriza
    /// conciliacao sobre nada.
    /// </summary>
    Task<ProtocoloMmLido?> ConsultarAsync(long protocoloId,CancellationToken ct);
}

public sealed record ResultadoConciliacaoMm(bool Conciliado,string Codigo,string Mensagem);

/// <summary>
/// Fecha uma linha de MM com o protocolo que JA EXISTE no Guardian, em vez de reenviar.
///
/// POR QUE ISTO EXISTE NO PRODUTO. Ate 30/11/2026 o unico jeito de uma linha de MM sair de
/// INDETERMINADO era o FecharAsync, chamado pelo motor com a resposta do POST em maos. Quando a
/// resposta se perde - e perdeu-se em vinte linhas nos tres QAS, porque o UPDATE do FecharAsync
/// era recusado com 42501 dentro de um catch -, a linha fica para sempre afirmando "Reservado
/// antes do POST; aguarda resultado comprovado", enquanto o protocolo existe e tem numero.
///
/// Reenviar nao resolve: cria um SEGUNDO protocolo no Guardian, e isso nao se desfaz daqui.
///
/// AS QUATRO CONFERENCIAS, e cada uma tem um erro real por tras:
///
///   REFERENCIA - "OC" + pedido. Obvia, e insuficiente sozinha.
///   AMBIENTE (1006) - os ambientes compartilham o Guardian e os numeros de pedido COLIDEM.
///     QAS120 e QAS130 tinham ambos o pedido 4500000050 preso; casar so pela referencia
///     atribuiria o protocolo de um a linha do outro, e nada recusaria, porque os dois existem.
///   ITEM (1009) - um pedido tem um protocolo POR ITEM. Numa varredura real, o protocolo 145 foi
///     devolvido para o item 10 e para o item 20 do pedido 4500000013; conciliar aquilo gravaria
///     o protocolo de um item no outro, e o UNIQUE de protocolo_id so acusaria na segunda linha.
///   ESTADO = 843 - o mesmo criterio que o AcmGuardianReconciliation usa para aceitar uma
///     conciliacao de ACM. Qualquer outro estado significa que o protocolo seguiu a vida, e
///     gravar CRIADO em cima disso afirmaria sobre um protocolo que nao esta onde o registro diz.
///
/// O QUE O REGISTRO PASSA A AFIRMAR. A linha fica CRIADO com protocolo e com http_status NULL,
/// marcada em conciliado_em (migracao 009M1). Isso NAO e uma lacuna: e a afirmacao exata de que
/// nao houve status medido. A alternativa - inventar um 200 - faria o banco afirmar uma medicao
/// que ninguem fez, e foi para evitar isso que a coluna existe.
/// </summary>
public sealed class ConciliacaoProtocoloMm(
    IRegistroProtocolosMm registro,
    ILeituraProtocoloMmGuardian leitura,
    string ambiente,
    TimeProvider? relogio=null)
{
    /// <summary>O estado em que um pre-cadastro pode ser conciliado. Ver AcmGuardianReconciliation.</summary>
    public const int EstadoConciliavel=843;
    private readonly TimeProvider tempo=relogio??TimeProvider.System;

    public async Task<ResultadoConciliacaoMm> ConciliarAsync(string pedido,string item,long protocoloId,CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if(protocoloId<=0)return new(false,"MM_CONCILIACAO_PROTOCOLO_INVALIDO","O id do protocolo tem de ser maior que zero.");
        if(string.IsNullOrWhiteSpace(pedido)||string.IsNullOrWhiteSpace(item))
            return new(false,"MM_CONCILIACAO_PEDIDO_INVALIDO","Pedido e item sao obrigatorios.");

        string pedidoCodigo,itemCodigo;
        try{pedidoCodigo=MapeadorProtocoloMm.Codigo(pedido);itemCodigo=MapeadorProtocoloMm.Codigo(item);}
        catch(InvalidOperationException){return new(false,"MM_CONCILIACAO_PEDIDO_INVALIDO","Pedido ou item fora do formato aceito.");}

        var linhas=await registro.LerAsync(ct);

        // A LINHA TEM DE ESTAR NA SITUACAO EXATA de "reservou e nao gravou". Nao basta existir:
        // uma linha ja fechada, ou recusada, nao e caso de conciliacao, e sobrescreve-la apagaria
        // um desfecho que foi medido.
        var alvo=linhas.FirstOrDefault(x=>x.Pedido==pedidoCodigo&&x.Item==itemCodigo);
        if(alvo is null)return new(false,"MM_CONCILIACAO_LINHA_INEXISTENTE","Nao ha linha para este pedido e item.");
        if(alvo.Estado!=Modelos.Mm.EstadoProtocoloMm.Indeterminado||alvo.Http is not null||alvo.ProtocoloId is not null)
            return new(false,"MM_CONCILIACAO_LINHA_NAO_PENDENTE",
                $"A linha esta em {alvo.Estado} com http={alvo.Http?.ToString()??"-"} e protocolo={alvo.ProtocoloId?.ToString()??"-"}; conciliacao vale so para reserva sem desfecho.");

        // O protocolo_id e UNIQUE no banco. Conferir aqui nomeia a OUTRA linha; deixar para o
        // banco produziria violacao de indice, que fala de constraint e nao de a quem o id pertence.
        var jaUsado=linhas.FirstOrDefault(x=>x.ProtocoloId==protocoloId);
        if(jaUsado is not null)
            return new(false,"MM_CONCILIACAO_PROTOCOLO_EM_USO",$"O protocolo {protocoloId} ja esta gravado em {jaUsado.Pedido}/{jaUsado.Item}.");

        ProtocoloMmLido? lido;
        try{lido=await leitura.ConsultarAsync(protocoloId,ct);}
        catch(OperationCanceledException) when(ct.IsCancellationRequested){throw;}
        catch(Exception erro)
        {
            // A CAUSA VAI NA MENSAGEM, e nao e trocada por um rotulo. Foi um catch que apagava a
            // causa - 42501 virando MM_GUARDIAN_INDISPONIVEL - que escondeu este defeito por
            // semanas em tres ambientes. Leitura nao conclusiva nao concilia, e diz por que.
            return new(false,"MM_CONCILIACAO_LEITURA_NAO_CONCLUSIVA",
                $"Nao consegui ler o protocolo {protocoloId}: {erro.GetType().Name}: {erro.Message}");
        }
        if(lido is null)
            return new(false,"MM_CONCILIACAO_PROTOCOLO_INEXISTENTE",$"O Guardian nao tem protocolo {protocoloId}.");

        var referencia=MapeadorProtocoloMm.Referencia(pedidoCodigo);
        if(lido.NumeroReferencia!=referencia)
            return new(false,"MM_CONCILIACAO_REFERENCIA_DIVERGENTE",$"O protocolo {protocoloId} tem referencia {lido.NumeroReferencia}, e esta linha e {referencia}.");
        if(lido.Ambiente!=ambiente)
            return new(false,"MM_CONCILIACAO_AMBIENTE_DIVERGENTE",$"O protocolo {protocoloId} e do ambiente {(lido.Ambiente.Length==0?"<vazio>":lido.Ambiente)}, e este e {ambiente}.");
        if(lido.Item!=itemCodigo)
            return new(false,"MM_CONCILIACAO_ITEM_DIVERGENTE",$"O protocolo {protocoloId} e do item {(lido.Item.Length==0?"<vazio>":lido.Item)}, e esta linha e o item {itemCodigo}.");
        if(lido.EstadoProtocolo!=EstadoConciliavel)
            return new(false,"MM_CONCILIACAO_ESTADO_NAO_CONCILIAVEL",$"O protocolo {protocoloId} esta em estado {lido.EstadoProtocolo}, e a conciliacao exige {EstadoConciliavel}.");

        var mensagem=$"Conciliado pela leitura do protocolo {protocoloId} no Guardian em {tempo.GetUtcNow():yyyy-MM-dd}; HTTP nao observado.";
        await registro.ConciliarAsync(alvo.Chave,protocoloId,mensagem,ct);
        return new(true,"MM_CONCILIACAO_GRAVADA",mensagem);
    }
}
