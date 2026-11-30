using FugaTES.Aplicacao.Modelos.Mm;
namespace FugaTES.Aplicacao.Contratos.Mm;
public interface IRegistroProtocolosMm
{
    Task<IReadOnlyList<RegistroProtocoloMm>> LerAsync(CancellationToken ct);
    Task<bool> TentarReservarAsync(RegistroProtocoloMm reserva,CancellationToken ct);
    Task FecharAsync(Guid reservaId,string chave,ResultadoProtocoloMm resultado,CancellationToken ct);
    /// <summary>
    /// Fecha a linha com um protocolo LIDO do Guardian, sem status HTTP - porque nao houve um.
    ///
    /// E metodo PROPRIO, e nao um FecharAsync com Http nulo, porque o FecharAsync recusa CRIADO
    /// sem 2xx (MM_OUTCOME_INVALID) e essa recusa esta certa: o caminho normal, quem envia e
    /// recebe resposta, tem de provar o 2xx. Conciliar e outra afirmacao - "este protocolo existe
    /// la, eu o li" -, e o banco a distingue pela coluna conciliado_em (migracao 009M1).
    ///
    /// A clausula exige a situacao de reserva sem desfecho. Linha ja fechada nao e conciliada:
    /// sobrescrever um desfecho medido por um lido seria perder a unica medicao que existe.
    /// </summary>
    Task ConciliarAsync(string chave,long protocoloId,string mensagem,CancellationToken ct);
}
