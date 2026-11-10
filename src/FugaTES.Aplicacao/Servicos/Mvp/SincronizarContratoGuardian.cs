using FugaTES.Aplicacao.Contratos.Guardian;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Servicos.SAP;

namespace FugaTES.Aplicacao.Servicos.Mvp;

public enum AcaoSincronizacaoContrato { NoAction, Create, Update, Indeterminado }
public sealed record ResultadoSincronizacaoContrato(AcaoSincronizacaoContrato Acao, string? CodigoConfirmado = null);

public sealed class SincronizarContratoGuardian(IGuardianContratoSincronizacaoGateway gateway)
{
    /// <summary>
    /// OS CAMPOS EM QUE O CONTRATO DO GUARDIAN DIFERE DO QUE NOS MONTARIAMOS. Vazio quer dizer
    /// identicos.
    ///
    /// POR QUE ISTO EXISTE, e nao so o booleano. Em 10/11/2026 tres contratos do QAS120 ficaram
    /// presos em R165U_EXISTING_CONTRACT_RECONCILIATION_REQUIRED, e esse codigo e tudo que o
    /// sistema dizia: nenhum dos NOVE campos comparados era nomeado. Para saber qual divergia o
    /// operador precisava consultar o Guardian por fora, campo por campo - e era mais rapido
    /// criar o protocolo a mao, que e exatamente o que ele fazia todas as noites.
    ///
    /// SAO NOMES DE CAMPO, NUNCA VALORES. O nome diz onde olhar; o valor e dado de negocio que
    /// nao tem por que atravessar para o journal nem para o banco de resultado. ResultadoFluxoMvp
    /// limita estes textos a 160 caracteres - os nove nomes juntos dao 134 com o prefixo, e por
    /// isso cabem; se um campo novo entrar na comparacao, o chamador trunca.
    ///
    /// A ORDEM E A DA COMPARACAO, nao alfabetica: assim a lista le como o codigo roda.
    /// </summary>
    public static string[] Divergencias(ContratoGuardianSet26 atual, ContratoGuardianSet26 desejado)
    {
        ArgumentNullException.ThrowIfNull(atual);
        ArgumentNullException.ThrowIfNull(desejado);
        var campos = new List<string>(9);
        if (atual.Codigo != desejado.Codigo) campos.Add("Codigo");
        if (atual.Descricao != desejado.Descricao) campos.Add("Descricao");
        if (atual.ValorContrato != desejado.ValorContrato) campos.Add("ValorContrato");
        if (atual.Estado != desejado.Estado) campos.Add("Estado");
        if (atual.ValorProximidadeFimContrato != desejado.ValorProximidadeFimContrato)
            campos.Add("ValorProximidadeFimContrato");
        if (atual.TipoLancamento != desejado.TipoLancamento) campos.Add("TipoLancamento");
        // Os tres ultimos so contam quando NOS temos o que comparar: desejado nulo significa "nao
        // declaramos isto", e nao "tem de estar vazio no Guardian". Era assim no booleano e
        // continua sendo - mudar aqui alteraria a regra de aceitacao, nao a mensagem.
        if (desejado.CodigoEmissor is not null && atual.CodigoEmissor != desejado.CodigoEmissor)
            campos.Add("CodigoEmissor");
        if (desejado.CodigoItem is not null && atual.CodigoItem != desejado.CodigoItem)
            campos.Add("CodigoItem");
        if (desejado.Veiculos is not null && (atual.Veiculos is null ||
            !atual.Veiculos.OrderBy(v => v.Codigo).ThenBy(v => v.PlacaVeiculo)
                .SequenceEqual(desejado.Veiculos.OrderBy(v => v.Codigo).ThenBy(v => v.PlacaVeiculo))))
            campos.Add("Veiculos");
        return [.. campos];
    }

    /// <remarks>
    /// Delega para <see cref="Divergencias"/> de proposito: enquanto eram duas implementacoes, a
    /// regra de aceitacao e a mensagem podiam discordar - e a que discordasse seria a mensagem,
    /// que e justamente a que o operador le.
    /// </remarks>
    public static bool Identicos(ContratoGuardianSet26 atual, ContratoGuardianSet26 desejado)
        => Divergencias(atual, desejado).Length == 0;

    public async Task<ResultadoSincronizacaoContrato> ExecutarAsync(ContratoGuardianSet26 desejado,
        CancellationToken ct, Action? antesDeEscrita = null)
    {
        // Read failures propagate without marking any external mutation.
        var consulta = await gateway.ConsultarAsync(desejado.Codigo, ct);
        if (consulta.Estado == EstadoConsultaContratoGuardian.Indeterminado)
            return new(AcaoSincronizacaoContrato.Indeterminado);
        var atual = consulta.Contrato;
        if (consulta.Estado == EstadoConsultaContratoGuardian.Existente)
        {
            if (atual is null || atual.Codigo != desejado.Codigo)
                return new(AcaoSincronizacaoContrato.Indeterminado);
            if (atual.TipoLancamento != desejado.TipoLancamento)
                throw new DecisaoFuncionalPendenteSapException("ACM_TIPO_LANCAMENTO_IMMUTABLE");
            if (Identicos(atual, desejado)) return new(AcaoSincronizacaoContrato.NoAction, atual.Codigo);
        }
        else if (consulta.Estado != EstadoConsultaContratoGuardian.InexistenteComprovado || atual is not null)
            return new(AcaoSincronizacaoContrato.Indeterminado);
        ct.ThrowIfCancellationRequested();
        var acao = atual is null ? AcaoSincronizacaoContrato.Create : AcaoSincronizacaoContrato.Update;
        antesDeEscrita?.Invoke();
        try
        {
            var resposta = atual is null
                ? await gateway.CadastrarComRespostaAsync(desejado, ct)
                : await gateway.AlterarComRespostaAsync(atual, desejado, ct);
            return resposta.CodigoContratoConfirmado == desejado.Codigo
                ? new(acao, desejado.Codigo) : new(AcaoSincronizacaoContrato.Indeterminado);
        }
        catch (Exception)
        {
            // A possible mutation with unknown outcome must never cause an automatic retry.
            return new(AcaoSincronizacaoContrato.Indeterminado);
        }
    }
}