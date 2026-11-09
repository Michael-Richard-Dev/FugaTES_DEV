using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Contratos.Mvp;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Contratos.Recebimento;
using FugaTES.Aplicacao.Modelos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Servicos.SAP;

namespace FugaTES.Aplicacao.Servicos.Mvp;

/// <param name="TipoPesagem">
/// O sentido do contrato, "E" ou "S". Entra no registro porque a referencia DEPENDE dele desde
/// 08/11/2026 ("ACM-6-D"), e ExigirReferenciaDisponivelAsync REGERA a referencia para comparar.
/// Sem o tipo aqui, aquela conferencia viraria uma checagem de formato - mais fraca do que a
/// igualdade exata que ela faz hoje.
/// </param>
public sealed record CamposAcmGuardianConfirmados(string NumeroContratoSap, string NumeroReferencia,
    string Estado, string TipoLancamento, string CodigoFluxo, string? TipoPesagem = null);

public sealed record RegraValorProximidadeFimAcm(decimal? ValorAprovado, string? EscopoOperacional = null)
{
    public decimal Resolver(string fluxo, string? centro)
    {
        if (fluxo != "ACM_ENTRADA" || !CentrosAcm.EhPermitido(centro))
            throw new DecisaoFuncionalPendenteSapException("ACM_VALOR_PROXIMIDADE_FIM");
        if (ValorAprovado is not null)
            return ValorAprovado >= 0m ? ValorAprovado.Value
                : throw new DecisaoFuncionalPendenteSapException("ACM_VALOR_PROXIMIDADE_FIM");
        // R6: temporary HML/MVP assumption; follow-up owner ARGOS / BRUNO / TOLEDO.
        if (string.Equals(EscopoOperacional, "HML", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(EscopoOperacional, "MVP", StringComparison.OrdinalIgnoreCase))
            return 0m;
        throw new DecisaoFuncionalPendenteSapException("ACM_VALOR_PROXIMIDADE_FIM");
    }
}

// Functional approval is bound to one immutable SAP contract version; it is not runtime write authorization.
public sealed record DecisaoContratoAcmGuardianComprovada(string NumeroContratoSap, long VersaoH4,
    string CodigoGuardian, string Estado, string TipoLancamento, string FonteAprovacao);

public sealed record TransportadoraAcmComprovada(string Codigo, string FonteTransacional);

public sealed class MapeadorContratoAcmGuardian(RegraValorProximidadeFimAcm? regra = null) : IMapeadorContratoAcmGuardian
{
    public static decimal ResolverValorProximidadeFim(VersaoContratoSapToledo versao, decimal? valorAprovado = null, string? escopoOperacional = null)
    {
        ArgumentNullException.ThrowIfNull(versao);
        if (versao.IntegracaoId == Guid.Empty || versao.NumeroContrato != versao.Snapshot.NumeroContrato)
            throw new DecisaoFuncionalPendenteSapException("ACM_CONTRACT_VERSION_IDENTITY_INVALID");
        _ = MapearCamposConfirmados(versao.Snapshot);
        return new RegraValorProximidadeFimAcm(valorAprovado, escopoOperacional).Resolver("ACM_ENTRADA", versao.Snapshot.Centro);
    }

    public static ContratoGuardianSet26 AplicarValorProximidadeFim(VersaoContratoSapToledo versao,
        ContratoGuardianSet26 comando, decimal? valorAprovado = null)
    {
        ArgumentNullException.ThrowIfNull(comando);
        return comando with { ValorProximidadeFimContrato = ResolverValorProximidadeFim(versao, valorAprovado) };
    }

    public ContratoGuardianSet26 MapearComDecisaoComprovada(VersaoContratoSapToledo versao,
        DecisaoContratoAcmGuardianComprovada decisao)
    {
        ArgumentNullException.ThrowIfNull(versao); ArgumentNullException.ThrowIfNull(decisao);
        if (versao.IntegracaoId == Guid.Empty || versao.NumeroContrato != versao.Snapshot.NumeroContrato ||
            decisao.NumeroContratoSap != versao.NumeroContrato || decisao.VersaoH4 != versao.Versao ||
            !CentrosAcm.EhPermitido(versao.Snapshot.Centro) || versao.Snapshot.TipoContrato != "AC3P" ||
            new[] { decisao.CodigoGuardian, decisao.Estado, decisao.TipoLancamento, decisao.FonteAprovacao }
                .Any(v => string.IsNullOrWhiteSpace(v) || new[] { "NÃO VALIDADO", "NAO VALIDADO", "PENDENTE" }.Contains(v.Trim(), StringComparer.OrdinalIgnoreCase)))
            throw new DecisaoFuncionalPendenteSapException("ACM_CONTRACT_FUNCTIONAL_APPROVAL_REQUIRED");
        var snapshot = versao.Snapshot;
        if (snapshot.QuantidadeContrato is null || snapshot.QuantidadeContrato < 0 || string.IsNullOrWhiteSpace(snapshot.DescricaoTipoContrato) ||
            new[] { "NÃO VALIDADO", "NAO VALIDADO", "PENDENTE" }.Contains(snapshot.DescricaoTipoContrato.Trim(), StringComparer.OrdinalIgnoreCase))
            throw new DecisaoFuncionalPendenteSapException("ACM_CONTRACT_QUANTITY_DESCRIPTION_REQUIRED");
        var proximidade = (regra ?? new RegraValorProximidadeFimAcm(null)).Resolver("ACM_ENTRADA", snapshot.Centro);
        // Quantity/peso is never substituted by ValorUnitario. Approved identifiers are copied verbatim, no suffix.
        return new(decisao.CodigoGuardian, snapshot.DescricaoTipoContrato, snapshot.QuantidadeContrato.Value,
            decisao.Estado, proximidade, decisao.TipoLancamento)
        { CodigoEmissor = snapshot.IdParceiro, CodigoItem = snapshot.Material };
    }

    public ContratoGuardianSet26 Mapear(VersaoContratoSapToledo versao)
    {
        _ = ResolverValorProximidadeFim(versao, regra?.ValorAprovado, regra?.EscopoOperacional);
        return Mapear(versao.Snapshot);
    }

    public static CamposAcmGuardianConfirmados MapearCamposConfirmados(ContratoSapToledoSnapshot contrato)
    {
        ArgumentNullException.ThrowIfNull(contrato);
        // R170: compra e venda sao aceitas. O sentido do lancamento e decidido pelo par tipo de
        // contrato + tipo de pesagem, a mesma regra de AcmInboundWindowOptions.EscopoContratoAprovado.
        // A operacao do SAP nao participa: ela varia para o mesmo sentido de negocio (10 e 30 sao
        // ambos compra) e nao acrescenta informacao sobre credito ou debito.
        if (!CentrosAcm.EhPermitido(contrato.Centro) || contrato.TipoContrato is not ("AC3P" or "AC3S"))
            throw new DecisaoFuncionalPendenteSapException("ACM_SCENARIO_NOT_APPROVED");
        var estado = contrato.StatusContrato == "T" ? "308102"
            : throw new DecisaoFuncionalPendenteSapException("ACM_ESTADO");
        // Compra credita saldo; venda debita. O sentido ja esta no tipo de contrato, e e so disso
        // que este mapeador precisa. Exigir aqui tambem a pesagem endureceria um caminho que nunca
        // dependeu dela e quebraria chamadores legitimos; quem exige o par fechado e o escopo
        // (janela R57, AcmAutomatico, o gate de preparacao e o predicado SQL do motor).
        var tipoLancamento = contrato.TipoContrato switch
        {
            "AC3P" => "309837",
            "AC3S" => "309838",
            _ => throw new DecisaoFuncionalPendenteSapException("ACM_TIPO_LANCAMENTO")
        };
        return new(contrato.NumeroContrato, GerarReferencia(contrato.NumeroContrato, contrato.TipoPesagem), estado,
            tipoLancamento, "FLX_RECEBIMENTO", contrato.TipoPesagem);
    }

    public static async Task ExigirReferenciaDisponivelAsync(CamposAcmGuardianConfirmados campos,
        IRepositorioCorrelacaoRecebimento correlacoes, CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(campos);
        ArgumentNullException.ThrowIfNull(correlacoes);
        ct.ThrowIfCancellationRequested();
        if (campos.NumeroReferencia != GerarReferencia(campos.NumeroContratoSap, campos.TipoPesagem))
            throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_INVALID");
        // An existing reference cannot prove the immutable H4 version link yet.
        if (await correlacoes.ObterPorDocumentoAsync(campos.NumeroReferencia, ct) is not null)
            throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_COLLISION_OR_UNPROVEN_LINK");
    }

    public ContratoGuardianSet26 Mapear(ContratoSapToledoSnapshot contrato)
    {
        var campos = MapearCamposConfirmados(contrato);
        var proximidade = (regra ?? new RegraValorProximidadeFimAcm(null)).Resolver("ACM_ENTRADA", contrato.Centro);
        if (contrato.QuantidadeContrato is null || contrato.QuantidadeContrato < 0 ||
            new[] { contrato.DescricaoTipoContrato, contrato.IdParceiro, contrato.Material }.Any(string.IsNullOrWhiteSpace))
            throw new DecisaoFuncionalPendenteSapException("ACM_CONTRATO_GUARDIAN_MAPPING");
        return new(contrato.NumeroContrato, contrato.DescricaoTipoContrato!, contrato.QuantidadeContrato.Value,
            campos.Estado, proximidade, campos.TipoLancamento)
        { CodigoEmissor = contrato.IdParceiro, CodigoItem = contrato.Material };
    }

    /// <param name="ambiente">
    /// O nome do ambiente, para o campo adicional 1006. Sem ele a montagem para com nome: um
    /// protocolo que nao diz de onde veio e o cruzamento que esse campo existe para evitar.
    /// </param>
    public static PreCadastroRecebimentoGuardianSet26 MapearPreCadastro(ContratoSapToledoSnapshot contrato,
        TransportadoraAcmComprovada? transportadora, string urlParaRetorno,
        bool transportadoraPreenchidaNoGuardian = false, string? ambiente = null)
    {
        // Explicit functional decision: the agent completes the carrier in Guardian.
        // Existing callers retain the previous fail-closed default; no BP fallback.
        if ((transportadora is null && !transportadoraPreenchidaNoGuardian) ||
            (transportadora is not null && (string.IsNullOrWhiteSpace(transportadora.Codigo) ||
            string.IsNullOrWhiteSpace(transportadora.FonteTransacional))))
            throw new DecisaoFuncionalPendenteSapException("ACM_CARRIER_SOURCE");
        if (transportadoraPreenchidaNoGuardian && transportadora is not null)
            throw new DecisaoFuncionalPendenteSapException("ACM_CARRIER_COMPLETION_AMBIGUOUS");
        var campos = MapearCamposConfirmados(contrato);
        if (string.IsNullOrWhiteSpace(contrato.Material) || string.IsNullOrWhiteSpace(contrato.IdParceiro))
            throw new DecisaoFuncionalPendenteSapException("ACM_PRECADASTRO_MAPPING");
        // A numeracao do Guardian de hoje. Aqui o TIPO DE PESAGEM vem do snapshot, nao deduzido
        // do tipo de contrato: e o valor que o SAP mandou, e deduzir esconderia o par misturado.
        IReadOnlyList<CampoAdicionalGuardianSet26> adicionais;
        try { adicionais = CamposAdicionaisAcm.Montar(contrato.TipoPesagem, contrato.Centro, ambiente); }
        catch (ArgumentException ex) { throw new DecisaoFuncionalPendenteSapException(ex.Message.Split(' ')[0]); }
        return new(0, campos.CodigoFluxo, contrato.Material, contrato.IdParceiro,
            transportadora?.Codigo, contrato.NumeroContrato, 1, campos.NumeroReferencia, urlParaRetorno,
            adicionais)
        { TransportadoraPreenchidaNoGuardian = transportadoraPreenchidaNoGuardian };
    }

    /// <summary>
    /// A referencia do protocolo de ACM: "ACM-" + contrato sem zeros + "-" + sentido.
    ///
    /// Formato fechado pelo operador em 08/11/2026, depois de ele criar o protocolo do contrato 6
    /// a mao e o Guardian aceitar: "ACM-6-D". Antes era "OC" + numero ("OC6"), que nasceu quando o
    /// fluxo tinha outro desenho.
    ///
    /// O SENTIDO VEM DO TIPO DE PESAGEM, e e o mesmo valor que vai no campo adicional 1000:
    ///   "E" (entrada)  -> "D" de descarga
    ///   "S" (saida)    -> "C" de carga
    /// Qualquer outro valor PARA aqui. Inventar um sentido seria escrever na etiqueta da balanca
    /// algo que ninguem decidiu, e a referencia e o que o operador le para achar a carga.
    ///
    /// O LIMITE SUBIU DE 10 PARA 20 porque o formato cresceu: "ACM-" + ate 10 digitos + "-D" da
    /// 16. O limite real do Guardian para este campo eu NAO conheco - o que sei e que ele aceitou
    /// "ACM-6-D", de 7. Se um dia um contrato longo passar de 20, para aqui com nome; se passar do
    /// limite do Guardian, ele recusa e a recusa nomeia o campo.
    /// </summary>
    public const int MaxReferencia = 20;

    private static string GerarReferencia(string numeroContrato, string? tipoPesagem)
    {
        if (string.IsNullOrEmpty(numeroContrato) || numeroContrato.Any(c => c is < '0' or > '9'))
            throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_INVALID");
        var numero = numeroContrato.TrimStart('0');
        if (numero.Length == 0)
            throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_INVALID");
        var sentido = tipoPesagem switch
        {
            "E" => "D",
            "S" => "C",
            _ => throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_SENTIDO_INVALIDO")
        };
        var referencia = "ACM-" + numero + "-" + sentido;
        if (referencia.Length > MaxReferencia)
            throw new DecisaoFuncionalPendenteSapException("ACM_REFERENCE_MAX_LENGTH");
        return referencia;
    }
}
