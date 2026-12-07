using System.Security.Cryptography;
using System.Text.Json;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Contratos.Guardian;
using FugaTES.Aplicacao.Servicos.Mvp;

namespace FugaTES.Aplicacao.Servicos.ManualRetry;

public sealed record AcmGuardianProtocolObservation(long Id,string ContractCode,string ItemCode,string EmitterCode,
    string Reference,int State,IReadOnlyDictionary<int,string> ExtraFields,string? Callback,string ResponseHash);
public sealed record AcmGuardianReconciliationSource(AcmRetrySnapshot Snapshot,VersaoContratoSapToledo Version,long? ProtocolId)
{public bool HasWeighingEvidence{get;init;}}
public sealed record AcmGuardianReconciliationRequest(Guid OperationId,Guid IntegrationId,long? ProtocolId,string SnapshotDigest,bool Confirm);
public sealed record AcmGuardianReconciliationResult(Guid IntegrationId,string Contract,string SnapshotDigest,string Code,string Message,
    bool CanApply=false,bool Applied=false,long? ProtocolId=null,string? Warning=null);
public sealed record AcmGuardianReconciliationProof(Guid OperationId,AcmGuardianReconciliationSource Source,AcmR57NormalContract Desired,
    ConsultaContratoGuardian Soap,AcmGuardianProtocolObservation? Protocol,string Environment,AcmRetryActor Actor,DateTimeOffset ObservedUtc);

public interface IAcmGuardianReconciliationRead
{
    Task<AcmR57NormalContract> PrepareAsync(VersaoContratoSapToledo version,CancellationToken ct);
    Task<ConsultaContratoGuardian> ReadContractAsync(string code,CancellationToken ct);
    Task<AcmGuardianProtocolObservation?> ReadProtocolAsync(long id,CancellationToken ct);
}
public interface IAcmGuardianReconciliationStore
{
    Task<AcmGuardianReconciliationSource?> LoadForReconciliationAsync(Guid id,CancellationToken ct);
    Task CommitReconciliationAsync(AcmGuardianReconciliationProof proof,CancellationToken ct);
}
public interface IAcmGuardianReconciliationClient
{
    bool Available=>true;
    Task<AcmGuardianReconciliationResult> PreviewReconciliationAsync(Guid id,long? protocolId,CancellationToken ct);
    Task<AcmGuardianReconciliationResult> ApplyReconciliationAsync(AcmGuardianReconciliationRequest request,CancellationToken ct);
}

public static class AcmGuardianReconciliationPolicy
{
    public static string? LocalBlock(AcmGuardianReconciliationSource s)
    {
        var a=s.Snapshot;var v=s.Version;
        if(!a.IdentityVerified||!a.LatestVersion||a.Synthetic||a.IntegrationId==Guid.Empty||a.Contract!=v.NumeroContrato||
            a.IntegrationId!=v.IntegracaoId||a.Version!=v.Versao||a.Fingerprint!=v.FingerprintSha256||
            !AcmManualRetryPolicy.Hash(a.Fingerprint)||a.Fingerprint!=a.CanonicalFingerprint)
            return "RECONCILIATION_SOURCE_UNPROVEN";
        if(a.Worker is not null||a.LeaseUntil is not null||a.HasPendingCommand||a.UnsafeAttempt||a.Indeterminate||
            a.State is not("PENDENTE" or "AGUARDANDO_REPROCESSAMENTO" or "AGUARDANDO_ACAO_MANUAL" or "FALHA_DEFINITIVA" or "CONCLUIDA"))
            return "RECONCILIATION_BUSY_OR_UNCERTAIN";
        if(a.HasProtocolOrCallback&&s.ProtocolId is null)return "RECONCILIATION_EXISTING_LINK_UNPROVEN";
        if(s.HasWeighingEvidence||a.Stage is not(null or "R165U_PRE_SEND_BLOCKED" or "R165U_SOAP_CONFIRMED" or
            "R165U_PROTOCOL_BLOCKED" or "R165Y_REST_REJECTED" or "R165U_CONFIRMED"))return "RECONCILIATION_LATER_STAGE_PRESENT";
        return null;
    }
    public static string? ExternalBlock(AcmGuardianReconciliationProof p)
    {
        var s=p.Source;var desired=p.Desired;var soap=p.Soap;
        if(LocalBlock(s) is {} local)return local;
        if(soap.Estado==EstadoConsultaContratoGuardian.InexistenteComprovado)return "GUARDIAN_CONTRACT_ABSENT";
        if(soap.Estado!=EstadoConsultaContratoGuardian.Existente||soap.Contrato is null||soap.SequencialContrato is not >0)
            return "GUARDIAN_CONTRACT_LOOKUP_UNPROVEN";
        if(desired.Contrato.Codigo!=s.Snapshot.Contract||desired.Contrato.CodigoEmissor is null||desired.Contrato.CodigoItem is null)
            return "RECONCILIATION_MAPPING_UNPROVEN";
        var diffs=SincronizarContratoGuardian.Divergencias(soap.Contrato,desired.Contrato);
        if(diffs.Length>0)return "GUARDIAN_CONTRACT_MISMATCH_"+string.Join('_',diffs);
        if(s.Snapshot.GuardianConfirmedCode is {} known&&known!=desired.Contrato.Codigo||
            s.Snapshot.GuardianRequestedCode is {} asked&&asked!=desired.Contrato.Codigo||
            s.Snapshot.Reference is {} reference&&reference!=desired.NumeroReferencia)
            return "RECONCILIATION_LOCAL_LINK_CONFLICT";
        if(p.Protocol is not {} protocol)return null;
        if(protocol.Id<=0||s.ProtocolId is {} linked&&linked!=protocol.Id||protocol.ContractCode!=desired.Contrato.Codigo||
            protocol.ItemCode!=desired.Contrato.CodigoItem||protocol.EmitterCode!=desired.Contrato.CodigoEmissor||
            protocol.Reference!=desired.NumeroReferencia||protocol.State!=843||!AcmManualRetryPolicy.Hash(protocol.ResponseHash))
            return "GUARDIAN_PROTOCOL_IDENTITY_MISMATCH";
        var fields=protocol.ExtraFields;var snapshot=s.Version.Snapshot;
        if(!fields.TryGetValue(1000,out var weighing)||weighing!=snapshot.TipoPesagem||
            !fields.TryGetValue(1001,out var center)||center!=snapshot.Centro||
            !fields.TryGetValue(1006,out var environment)||environment!=p.Environment)
            return "GUARDIAN_PROTOCOL_SCOPE_MISMATCH";
        return null;
    }
    public static string Metadata(AcmGuardianReconciliationProof p)=>"U:"+
        Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(p.Desired)))+":"+
        (p.Protocol is null?"":p.Protocol.ResponseHash)+":"+p.Soap.SequencialContrato;
    public static string? Warning(AcmGuardianProtocolObservation? p)=>p is null?null:
        Uri.TryCreate(p.Callback,UriKind.Absolute,out var u)&&u.Host.Equals("webhook.site",StringComparison.OrdinalIgnoreCase)
        ?"CALLBACK_EXTERNAL_NOT_FUGATES":"CALLBACK_BINDING_REQUIRES_REVIEW";
}

// Read-only Guardian surface: no create/update/dispatch method is available to this service.
public sealed class AcmGuardianReconciliationService(IAcmGuardianReconciliationStore store,IAcmGuardianReconciliationRead guardian,
    TimeProvider clock,string environment)
{
    static bool ActorValid(AcmRetryActor actor)=>actor.Authenticated&&
        System.Text.RegularExpressions.Regex.IsMatch(actor.Sid,@"\AS-1-5-21-[0-9]+-[0-9]+-[0-9]+-[0-9]+\z");
    static AcmGuardianReconciliationResult Block(Guid id,string code,string contract="",string digest="")=>new(id,contract,digest,code,
        code switch{
            "GUARDIAN_CONTRACT_ABSENT"=>"Contrato não encontrado no Guardian. Nenhum cadastro foi enviado.",
            "RECONCILIATION_BUSY_OR_UNCERTAIN"=>"Há processamento, comando pendente ou resultado incerto. A conciliação não alterou o estado.",
            "GUARDIAN_PROTOCOL_NOT_FOUND"=>"O protocolo informado não foi encontrado no contexto Guardian configurado.",
            "RECONCILIATION_SNAPSHOT_CHANGED"=>"O registro mudou durante a consulta. Consulte novamente antes de confirmar.",
            _=>"Não foi possível comprovar o vínculo Guardian. Nenhum novo cadastro foi enviado. Código: "+code});
    async Task<(AcmGuardianReconciliationResult Result,AcmGuardianReconciliationProof? Proof)> Inspect(Guid id,long? protocolId,AcmRetryActor actor,CancellationToken ct)
    {
        if(!ActorValid(actor))return(Block(id,"AUTHENTICATION_REQUIRED"),null);
        if(id==Guid.Empty||protocolId is <=0)return(Block(id,"RECONCILIATION_INVALID_ID"),null);
        try
        {
            var source=await store.LoadForReconciliationAsync(id,ct);
            if(source is null)return(Block(id,"NOT_FOUND"),null);
            var s=source.Snapshot;var digest=s.Digest();
            if(AcmGuardianReconciliationPolicy.LocalBlock(source) is {} local)return(Block(id,local,s.Contract,digest),null);
            if(protocolId is {} supplied&&source.ProtocolId is {} linked&&supplied!=linked)
                return(Block(id,"RECONCILIATION_LOCAL_PROTOCOL_CONFLICT",s.Contract,digest),null);
            var selected=protocolId??source.ProtocolId;
            var desired=await guardian.PrepareAsync(source.Version,ct);
            var soap=await guardian.ReadContractAsync(desired.Contrato.Codigo,ct);
            var protocol=selected is {} number?await guardian.ReadProtocolAsync(number,ct):null;
            if(selected is not null&&(protocol is null||protocol.Id!=selected))return(Block(id,"GUARDIAN_PROTOCOL_NOT_FOUND",s.Contract,digest),null);
            var proof=new AcmGuardianReconciliationProof(Guid.Empty,source,desired,soap,protocol,environment,actor,clock.GetUtcNow());
            if(AcmGuardianReconciliationPolicy.ExternalBlock(proof) is {} block)return(Block(id,block,s.Contract,digest),null);
            if(protocol is not null&&source.ProtocolId==protocol.Id&&s.State=="CONCLUIDA"&&s.Stage=="R165U_CONFIRMED"&&
                s.JournalStatus=="AGUARDANDO_CALLBACK"&&s.GuardianConfirmedCode==desired.Contrato.Codigo)
                return(new(id,s.Contract,digest,"ALREADY_COMPLETED","Cadastro concluído — protocolo "+protocol.Id+
                    " já conferido no Guardian e vinculado no FugaTES.",ProtocolId:protocol.Id,Warning:AcmGuardianReconciliationPolicy.Warning(protocol)),null);
            return(new(id,s.Contract,digest,protocol is null?"PROTOCOL_ID_REQUIRED":"READY_TO_RECONCILE",
                protocol is null?"Contrato confirmado no Guardian. Informe o ID se o protocolo já foi criado manualmente; sem ID, será registrado apenas contrato cadastrado / protocolo pendente.":
                "Contrato e protocolo "+protocol.Id+" conferidos no Guardian. Confirme para atualizar o FugaTES sem novo cadastro.",
                true,ProtocolId:protocol?.Id,Warning:AcmGuardianReconciliationPolicy.Warning(protocol)),proof);
        }
        catch(OperationCanceledException) when(ct.IsCancellationRequested){throw;}
        catch(AcmR57BlockedException e){return(Block(id,e.Code),null);}
        catch{return(Block(id,"GUARDIAN_RECONCILIATION_LOOKUP_UNAVAILABLE"),null);}
    }
    public async Task<AcmGuardianReconciliationResult> PreviewAsync(Guid id,long? protocolId,AcmRetryActor actor,CancellationToken ct)
        =>(await Inspect(id,protocolId,actor,ct)).Result;
    public async Task<AcmGuardianReconciliationResult> ApplyAsync(AcmGuardianReconciliationRequest request,AcmRetryActor actor,CancellationToken ct)
    {
        if(!request.Confirm||request.OperationId==Guid.Empty||!AcmManualRetryPolicy.Hash(request.SnapshotDigest))
            return Block(request.IntegrationId,"RECONCILIATION_CONFIRMATION_REQUIRED");
        var (result,proof)=await Inspect(request.IntegrationId,request.ProtocolId,actor,ct);
        if(proof is null)return result;
        if(result.SnapshotDigest!=request.SnapshotDigest)return Block(request.IntegrationId,"RECONCILIATION_SNAPSHOT_CHANGED");
        try{await store.CommitReconciliationAsync(proof with{OperationId=request.OperationId},ct);}
        catch{return Block(request.IntegrationId,"RECONCILIATION_COMMIT_UNVERIFIED_NO_RETRY");}
        return result with{Applied=true,CanApply=false,Code=proof.Protocol is null?"CONTRACT_CONFIRMED_PROTOCOL_PENDING":"REGISTRATION_CONFIRMED",
            Message=proof.Protocol is null?"Contrato cadastrado no Guardian. Protocolo pendente; nenhum novo cadastro enviado.":
            "Cadastro concluído — protocolo "+proof.Protocol.Id+" vinculado ao contrato "+result.Contract+". Nenhum novo cadastro enviado."};
    }
}
