using System.Globalization;
using System.Text.Json.Serialization;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.Guardian;

using FugaTES.Aplicacao.Configuracao;
namespace FugaTES.Aplicacao.Servicos.Mvp;

public interface IAcmGuardianBusinessFailure { int? BusinessErrorCode { get; } }
public interface IAcmGuardianHttpFailure
{
    int HttpStatusCode { get; }
    string SafeCode { get; }
    string? SafeBusinessMessage { get; }
    bool ResultadoIndeterminado { get; }

    /// <summary>
    /// A recusa diz que o CONTRATO nao existe - e isso e transitorio quando fomos nos que
    /// acabamos de cria-lo no mesmo ciclo. Padrao falso: so quem sabe ler a resposta do Guardian
    /// pode afirmar isso, e afirmar por omissao seria transformar falha definitiva em laco.
    /// </summary>
    bool ContratoNaoEncontrado => false;
}
public interface IAcmR57RuntimeGate
{
    string? Bloqueio(VersaoContratoSapToledo versao);
    bool ExigeContratoNovo => false;
    bool CorrelationPermitida(string correlationId) => true;
}
// A functional approval is not a runtime authorization. No permissive runtime implementation is registered.
public sealed class AcmR57RuntimeDisabled : IAcmR57RuntimeGate
{
    public string? Bloqueio(VersaoContratoSapToledo versao) => "R57_RUNTIME_WRITE_DISABLED";
}
public interface IAcmR57Preparacao { AcmR57Vinculos Obter(VersaoContratoSapToledo versao); }
public sealed class AcmR57PreparacaoPendente : IAcmR57Preparacao
{
    public AcmR57Vinculos Obter(VersaoContratoSapToledo versao) => throw new AcmR57BlockedException("R57_FUNCTIONAL_SOURCES_REQUIRED");
}
public sealed class AcmR57BlockedException(string code) : Exception(code) { public string Code { get; }=code; }

// Every value is scoped to the immutable inbound fingerprint, SAP item and centre.
// Sources are references, never credentials. No BP/material identity fallback.
public sealed record AcmR57Vinculos(string NumeroContratoSap,string? ItemSap,string CentroSap,string FingerprintSap,
    string CodigoContratoGuardian,string EstadoGuardian,string TipoLancamentoGuardian,
    string SapBusinessPartner,string SapMaterial,string CodigoEmissorGuardian,string CodigoItemGuardian,
    string DocumentoOperacao,decimal PesoOrigem,string NumeroReferencia,string ValorCampoAdicional,
    string CallbackOperacional,string FonteMapeamentos,string FonteDocumento,string FontePeso,
    string FonteCampoAdicional,bool CallbackHomologado)
{
    public AcmR104RestBinding? RestBinding { get; init; }
    public AcmR104CallbackBinding? CallbackBinding { get; init; }
    public AcmR104CorrelationBinding? CorrelationBinding { get; init; }

    /// <summary>
    /// O nome do ambiente, para o campo adicional 1006 do protocolo. Propriedade com init, e nao
    /// posicional, para nao mexer nas vinte e uma posicoes deste record - mas e exigida na pratica:
    /// sem ela CamposAdicionaisAcm.Montar para com nome.
    /// </summary>
    public string? Ambiente { get; init; }
}

public sealed record DocumentoAcmR57(string Descricao,string PesoOrigem);
public sealed record DadosPreCadastroAcmR57(int Id,string CodigoItem,string CodigoEmissor,string CodigoContrato,
    [property:JsonIgnore(Condition=JsonIgnoreCondition.WhenWritingNull)] IReadOnlyList<DocumentoAcmR57>? Documentos,string NumeroReferencia,IReadOnlyList<CampoAdicionalGuardianSet26> CamposAdicionais)
{
    [JsonIgnore(Condition=JsonIgnoreCondition.WhenWritingNull)] public string? CodigoTransportadora { get; init; }
    [JsonIgnore(Condition=JsonIgnoreCondition.Never)] public string? CodigoFluxo { get; init; }
    [JsonIgnore(Condition=JsonIgnoreCondition.WhenWritingNull)] public int? IdAgenda { get; init; }
}
public sealed record PreCadastroAcmR57(string Callback,DadosPreCadastroAcmR57 Dados)
{
    // Evidence from the authorized HML callback configuration; default is not approved.
    // Never transmitted as an API property or used to relax the runtime write gate.
    [JsonIgnore] public bool CallbackHomologado { get; init; }
    [JsonIgnore] public AcmR104CallbackBinding? CallbackBinding { get; init; }
    [JsonIgnore] public bool CriacaoInicialSemDadosPesagem { get; init; }
}
public sealed record ProtocoloAcmR57(long Id,string CodigoContrato,string CodigoItem,string CodigoEmissor,
    string NumeroReferencia,string? NumeroTicket=null);
public interface IAcmPreCadastroMinimoGatewayR57
{
    Task<ProtocoloAcmR57> EnviarMinimoAcmAsync(PreCadastroAcmR57 comando,CancellationToken ct);
}
public sealed record AcmR57Plano(ContratoGuardianSet26 Contrato,PreCadastroAcmR57 Protocolo);

public static class AcmR57Mapping
{
    /// <summary>
    /// A RECUSA DO GUARDIAN NOMEIA O CONTRATO? E, portanto, e transitoria quando fomos nos que
    /// acabamos de cria-lo.
    ///
    /// Vive aqui, e nao dentro da excecao de transporte, por duas razoes: e uma regra de NEGOCIO
    /// sobre o que a recusa significa, e a excecao tem construtor interno - a regra ficaria sem
    /// teste, que e exatamente como este defeito sobreviveu a tres contratos.
    ///
    /// SO O 400. Com 5xx nao se sabe se o protocolo foi criado; tratar como dependencia externa
    /// autorizaria um reenvio que pode duplicar.
    /// </summary>
    /// <param name="corpoSeguro">O corpo JA SANITIZADO da resposta. Valores podem estar redigidos;
    /// o que importa e o NOME do campo recusado, que o sanitizador preserva.</param>
    public static bool RecusaNomeiaContrato(int httpStatus, string? corpoSeguro)
    {
        if (httpStatus != 400 || string.IsNullOrEmpty(corpoSeguro)) return false;
        try
        {
            using var documento = System.Text.Json.JsonDocument.Parse(corpoSeguro);
            if (documento.RootElement.ValueKind != System.Text.Json.JsonValueKind.Object) return false;
            foreach (var propriedade in documento.RootElement.EnumerateObject())
            {
                var nome = propriedade.Name;
                var ponto = nome.LastIndexOf('.');
                if (ponto >= 0) nome = nome[(ponto + 1)..];
                if (string.Equals(nome, "codigoContrato", StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }
        catch (System.Text.Json.JsonException) { return false; }
    }

    public static AcmR57Plano Criar(VersaoContratoSapToledo version,AcmR57Vinculos links)
    {
        var s=version.Snapshot;
        if(version.IntegracaoId==Guid.Empty || version.Versao<=0 || version.NumeroContrato!=s.NumeroContrato ||
            links.NumeroContratoSap!=s.NumeroContrato || links.ItemSap!=s.Item || links.CentroSap!=s.Centro ||
            links.FingerprintSap!=version.FingerprintSha256 || links.SapBusinessPartner!=s.IdParceiro || links.SapMaterial!=s.Material)
            throw new AcmR57BlockedException("R57_SOURCE_IDENTITY_MISMATCH");
        if(new FugaTES.Aplicacao.Servicos.ContratosSapToledo.ContratoSapToledoCanonicalizer().Canonicalizar(s).FingerprintSha256!=version.FingerprintSha256)
            throw new AcmR57BlockedException("R57_SOURCE_FINGERPRINT_MISMATCH");
        // R89: Item/UnidCont are optional in historical H4. When Item is absent,
        // ItemSap must also be absent: the identity comparison above remains strict.
        // Neither optional field is serialized into the approved SOAP/REST payloads.
        foreach(var v in new[]{s.NumeroContrato,s.Centro,s.TipoContrato,s.DescricaoTipoContrato,s.IdParceiro,s.Material,s.OperacaoContrato,s.StatusContrato})
            Require(v,160,"R57_INBOUND_REQUIRED_FIELDS");
        if(s.Item is not null) Require(s.Item,160,"R57_INBOUND_REQUIRED_FIELDS");
        if(s.UnidCont is not null) Require(s.UnidCont,160,"R57_INBOUND_REQUIRED_FIELDS");
        // O PAR FECHADO, e nao "AC3P".
        //
        // Ate 09/11/2026 esta linha exigia AC3P, e com isso contrato de VENDA nunca chegava ao
        // envio - mesmo o R170 tendo aprovado venda em tres lugares (EscopoContratoAprovado, o
        // escopo SQL do motor e o TipoLancamento 309838 do mapeador). Os contratos 7 e 8 do QAS120
        // pararam aqui depois de passar por todos eles: venda aprovada e meia.
        //
        // A troca tambem APERTA: antes bastava o tipo, agora o tipo tem de vir com a pesagem
        // correspondente (AC3P+E ou AC3S+S), que e a mesma regra que o motor usa para selecionar.
        if(!CentrosAcm.EhPermitido(s.Centro) ||
            !AcmInboundWindowOptions.EscopoContratoAprovado(s.TipoContrato,s.TipoPesagem) ||
            s.QuantidadeContrato is null or <0)
            throw new AcmR57BlockedException("R57_INBOUND_SCENARIO_INVALID");
        Require(links.CodigoContratoGuardian,20,"R57_CONTRACT_CODE_UNAPPROVED");
        if(s.NumeroContrato.Any(c=>!char.IsAsciiDigit(c)) || links.CodigoContratoGuardian.Any(c=>!char.IsAsciiDigit(c)) ||
            s.NumeroContrato.TrimStart('0')!=links.CodigoContratoGuardian.TrimStart('0') || links.CodigoContratoGuardian.All(c=>c=='0'))
            throw new AcmR57BlockedException("R57_CONTRACT_REPRESENTATION_UNAPPROVED");
        // R69 homologation belongs to this contract/scenario only. Future contracts retain their scoped mappings.
        if(s.NumeroContrato.TrimStart('0')=="1106")
        {
            if(s.OperacaoContrato!="10" || s.StatusContrato!="T")
                throw new AcmR57BlockedException("R69_BUSINESS_SCENARIO_UNAPPROVED");
            if(links.CodigoEmissorGuardian!="20000184")
                throw new AcmR57BlockedException("R69_HOMOLOGATED_EMITTER_REQUIRED");
            if(links.CodigoContratoGuardian!="1106" || links.CodigoItemGuardian!="7000000" ||
                links.EstadoGuardian!="308102" || links.TipoLancamentoGuardian!="309837" ||
                // A homologacao do 1106 foi feita com "OC1106". O formato mudou em 08/11/2026 para
                // ACM-{contrato}-{D|C}, e as DUAS formas valem aqui: exigir so a antiga travaria o
                // 1106 se ele voltar a fluir, e trocar pela nova apagaria o que o negocio homologou.
                links.NumeroReferencia is not ("OC1106" or "ACM-1106-D"))
                throw new AcmR57BlockedException("R69_BUSINESS_APPROVAL_MISMATCH");
        }
        Require(links.CodigoEmissorGuardian,20,"R57_EMITTER_MAPPING_REQUIRED");
        Require(links.CodigoItemGuardian,30,"R57_ITEM_MAPPING_REQUIRED");
        foreach(var v in new[]{links.EstadoGuardian,links.TipoLancamentoGuardian,links.FonteMapeamentos})
            Require(v,160,"R57_PROVEN_FUNCTIONAL_SOURCE_REQUIRED");
        Require(links.NumeroReferencia,MapeadorContratoAcmGuardian.MaxReferencia,"R57_REFERENCE_INVALID");
        IReadOnlyList<DocumentoAcmR57>? documents=null;
        if(!string.IsNullOrEmpty(links.DocumentoOperacao))
        {
            Require(links.DocumentoOperacao,40,"R57_OPERATION_DOCUMENT_REQUIRED");
            Require(links.FonteDocumento,160,"R57_PROVEN_FUNCTIONAL_SOURCE_REQUIRED");
            Require(links.FontePeso,160,"R57_PROVEN_FUNCTIONAL_SOURCE_REQUIRED");
            var weight=links.PesoOrigem.ToString("G29",CultureInfo.InvariantCulture);
            if(links.PesoOrigem<0 || weight.Length>13)throw new AcmR57BlockedException("R57_ORIGIN_WEIGHT_INVALID");
            documents=[new(links.DocumentoOperacao,weight)];
        }
        else if(!string.IsNullOrEmpty(links.FonteDocumento) || !string.IsNullOrEmpty(links.FontePeso) || links.PesoOrigem!=0m)
            throw new AcmR57BlockedException("R69_DOCUMENT_SOURCE_PARTIAL");
        if(!AcmR104CallbackPolicy.Validar(links.CallbackOperacional,links.CallbackHomologado,links.CallbackBinding))
            throw new AcmR57BlockedException("R57_CALLBACK_NOT_APPROVED");
        var rest=links.RestBinding;
        if(rest is null || rest.IntegracaoId!=version.IntegracaoId || rest.VersaoH4!=version.Versao ||
            rest.Fingerprint!=version.FingerprintSha256 || rest.NumeroContratoSap!=version.NumeroContrato)
            throw new AcmR57BlockedException("R104_REST_BINDING_REQUIRED");
        Require(rest.CodigoTransportadora,20,"R104_CARRIER_REQUIRED");
        Require(rest.CodigoFluxo,50,"R104_FLOW_REQUIRED");
        Require(rest.FonteTransportadora,160,"R104_CARRIER_EVIDENCE_REQUIRED");
        Require(rest.FonteFluxo,160,"R104_FLOW_EVIDENCE_REQUIRED");
        var contract=new ContratoGuardianSet26(links.CodigoContratoGuardian,s.DescricaoTipoContrato!,s.QuantidadeContrato.Value,
            links.EstadoGuardian,0m,links.TipoLancamentoGuardian){CodigoEmissor=links.CodigoEmissorGuardian,CodigoItem=links.CodigoItemGuardian};
        var request=new PreCadastroAcmR57(links.CallbackOperacional,new(0,links.CodigoItemGuardian,links.CodigoEmissorGuardian,
            links.CodigoContratoGuardian,documents,links.NumeroReferencia,
            CamposAdicionaisAcm.Montar(s.TipoPesagem,s.Centro,links.Ambiente))
            {CodigoTransportadora=rest.CodigoTransportadora,CodigoFluxo=rest.CodigoFluxo})
            {CallbackHomologado=links.CallbackHomologado,CallbackBinding=links.CallbackBinding};
        Validar(request);
        return new(contract,request);
    }

    public static void Validar(PreCadastroAcmR57 request)
    {
        ArgumentNullException.ThrowIfNull(request);
        if(!AcmR104CallbackPolicy.Validar(request.Callback,request.CallbackHomologado,request.CallbackBinding))
            throw new AcmR57BlockedException("R57_CALLBACK_NOT_APPROVED");
        var d=request.Dados;
        if(d is null || d.Id!=0)throw new AcmR57BlockedException("R57_REST_ID_INVALID");
        Require(d.CodigoContrato,20,"R57_REST_CONTRACT_REQUIRED");Require(d.CodigoItem,30,"R57_ITEM_MAPPING_REQUIRED");
        Require(d.CodigoEmissor,20,"R57_EMITTER_MAPPING_REQUIRED");Require(d.NumeroReferencia,MapeadorContratoAcmGuardian.MaxReferencia,"R57_REFERENCE_INVALID");
        if (request.CriacaoInicialSemDadosPesagem)
        {
            if (d.CodigoTransportadora is not null || d.CodigoFluxo is not null || d.Documentos is not null || d.IdAgenda is not (0 or 1))
                throw new AcmR57BlockedException("R165U_INITIAL_PROTOCOL_FIELDS_INVALID");
        }
        else
        {
            Require(d.CodigoTransportadora,20,"R104_CARRIER_REQUIRED");
            Require(d.CodigoFluxo,50,"R104_FLOW_REQUIRED");
        }
        if(d.Documentos is not null)
        {
            if(d.Documentos.Count!=1 || d.Documentos[0] is null)throw new AcmR57BlockedException("R57_OPERATION_DOCUMENT_REQUIRED");
            Require(d.Documentos[0].Descricao,40,"R57_OPERATION_DOCUMENT_REQUIRED");Require(d.Documentos[0].PesoOrigem,13,"R57_ORIGIN_WEIGHT_INVALID");
            if(!decimal.TryParse(d.Documentos[0].PesoOrigem,NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var weight) || weight<0)
                throw new AcmR57BlockedException("R57_ORIGIN_WEIGHT_INVALID");
        }
        // DOIS CONJUNTOS NOMEADOS, cada um conferido inteiro - nao "aceita qualquer coisa".
        // O atual (1000 sentido, 1001 centro, 1003 "0", 1006 ambiente) e o que o Guardian aceitou
        // no protocolo 98 em 09/11/2026; o historico (1000 tipo, 1002 centro, 1003 operacao) e o
        // de 25/10 e continua aqui porque outro fluxo ainda o monta. Ver CamposAdicionaisAcm.
        var numeros = d.CamposAdicionais?.Where(c => c is not null).Select(c => c.Numero).ToArray();
        if(d.CamposAdicionais is null || d.CamposAdicionais.Any(c=>c is null) ||
            numeros!.Length != d.CamposAdicionais.Count ||
            !(CamposAdicionaisAcm.Atuais(numeros) || CamposAdicionaisAcm.Historicos(numeros)))
            throw new AcmR57BlockedException("R57_ADDITIONAL_FIELD_INVALID");
        if(CamposAdicionaisAcm.Atuais(numeros))
        {
            var valor = d.CamposAdicionais.Single(c=>c.Numero==1000).Valor;
            if(valor is not ("E" or "S"))throw new AcmR57BlockedException("R57_ADDITIONAL_FIELD_INVALID");
            if(d.CamposAdicionais.Single(c=>c.Numero==1003).Valor!=CamposAdicionaisAcm.ValorCampo1003)
                throw new AcmR57BlockedException("R57_ADDITIONAL_FIELD_INVALID");
            if(!CentrosAcm.EhPermitido(d.CamposAdicionais.Single(c=>c.Numero==1001).Valor))
                throw new AcmR57BlockedException("R57_ADDITIONAL_FIELD_INVALID");
        }
        foreach(var field in d.CamposAdicionais)Require(field.Valor,50,"R57_ADDITIONAL_VALUE_REQUIRED");
        // A HOMOLOGACAO DO 1106 VALE NAS DUAS NUMERACOES.
        //
        // Ela foi feita em 25/10/2026 com a trinca (1000 AC3P, 1002 3011, 1003 10) e a referencia
        // OC1106. Exigir so aquela forma travaria o 1106 se ele voltasse a fluir hoje; trocar
        // pela nova apagaria o que o negocio homologou. Entao cada numeracao e conferida pelos
        // valores que fazem sentido NELA - no conjunto atual o 1000 e o sentido ("E", porque o
        // 1106 e compra) e o centro esta no 1001.
        var campos1106 = CamposAdicionaisAcm.Atuais(numeros)
            ? d.CamposAdicionais.Any(c=>c.Numero==1000&&c.Valor=="E") &&
              d.CamposAdicionais.Any(c=>c.Numero==1001&&c.Valor=="3011") &&
              d.CamposAdicionais.Any(c=>c.Numero==1003&&c.Valor==CamposAdicionaisAcm.ValorCampo1003)
            : d.CamposAdicionais.Any(c=>c.Numero==1000&&c.Valor=="AC3P") &&
              d.CamposAdicionais.Any(c=>c.Numero==1002&&c.Valor=="3011") &&
              d.CamposAdicionais.Any(c=>c.Numero==1003&&c.Valor=="10");
        if(!request.CriacaoInicialSemDadosPesagem && d.CodigoContrato.TrimStart('0')=="1106" && (d.CodigoContrato!="1106" || d.CodigoEmissor!="20000184" ||
            d.CodigoItem!="7000000" || d.NumeroReferencia is not ("OC1106" or "ACM-1106-D") || !campos1106))
            throw new AcmR57BlockedException("R69_BUSINESS_APPROVAL_MISMATCH");
    }
    public static bool RespostaConfere(ProtocoloAcmR57 response,PreCadastroAcmR57 request)
        => response.Id>0 && response.CodigoContrato==request.Dados.CodigoContrato && response.CodigoItem==request.Dados.CodigoItem &&
           response.CodigoEmissor==request.Dados.CodigoEmissor && response.NumeroReferencia==request.Dados.NumeroReferencia &&
           (response.NumeroTicket is null || !string.IsNullOrWhiteSpace(response.NumeroTicket));
    private static void Require(string? value,int max,string code)
    {
        if(string.IsNullOrWhiteSpace(value) || value!=value.Trim() || value.Length>max || value.Any(char.IsControl) ||
           new[]{"NÃO VALIDADO","NAO VALIDADO","PENDENTE"}.Contains(value,StringComparer.OrdinalIgnoreCase))
            throw new AcmR57BlockedException(code);
    }
}
