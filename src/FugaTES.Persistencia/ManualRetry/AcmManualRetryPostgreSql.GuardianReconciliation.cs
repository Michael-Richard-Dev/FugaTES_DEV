using System.Data;
using System.Globalization;
using System.Text.Json;
using FugaTES.Aplicacao.Contratos.ContratosSapToledo;
using FugaTES.Aplicacao.Modelos.ContratosSapToledo;
using FugaTES.Aplicacao.Servicos.ManualRetry;
using FugaTES.Persistencia.MotorIntegracao;
using Npgsql;
using NpgsqlTypes;

namespace FugaTES.Persistencia.ManualRetry;

public sealed partial class AcmManualRetryPostgreSql : IAcmGuardianReconciliationStore
{
    static async Task<AcmGuardianReconciliationSource?> ReconciliationSource(NpgsqlConnection c,NpgsqlTransaction tx,Guid id,CancellationToken ct)
    {
        var snapshot=await Snapshot(c,tx,id,ct);if(snapshot is null)return null;
        await using var cmd=Cmd(c,tx,"""
            select v.numero_contrato,v.versao,v.fingerprint_sha256,v.payload_contrato::text,v.criado_em,
                   v.guardian_protocolo_id,p.protocolo_guardian,
                   v.guardian_numero_ticket is not null or v.guardian_callback_id is not null or v.guardian_callback_sequencial is not null
                   or p.numero_ticket_guardian is not null or exists(select 1 from fugates.correlacao_guardian_evento e where e.integracao_id=v.integracao_id)
            from fugates.contrato_sap_toledo_versao v
            left join fugates.projecao_resultado_fluxo_mvp p on p.integracao_id=v.integracao_id
            where v.integracao_id=@id
            """,id);
        await using var r=await cmd.ExecuteReaderAsync(ct);if(!await r.ReadAsync(ct))throw new InvalidOperationException("RECONCILIATION_SOURCE_MISSING");
        var version=new VersaoContratoSapToledo(ResultadoRegistroVersaoContrato.JaExistente,r.GetString(0),r.GetInt64(1),r.GetString(2),id,
            JsonSerializer.Deserialize<ContratoSapToledoSnapshot>(r.GetString(3),Json)!){RecebidoEmUtc=r.GetFieldValue<DateTimeOffset>(4)};
        long? protocol=r.IsDBNull(5)?null:r.GetInt64(5);
        if(!r.IsDBNull(6))
        {
            if(!long.TryParse(r.GetString(6),NumberStyles.None,CultureInfo.InvariantCulture,out var journal)||journal<=0||protocol is {} h4&&h4!=journal)
                throw new InvalidOperationException("RECONCILIATION_PROTOCOL_LINK_CONFLICT");
            protocol=journal;
        }
        var weighing=r.GetBoolean(7);
        if(await r.ReadAsync(ct))throw new InvalidOperationException("RECONCILIATION_SOURCE_AMBIGUOUS");
        return new(snapshot,version,protocol){HasWeighingEvidence=weighing};
    }
    public async Task<AcmGuardianReconciliationSource?> LoadForReconciliationAsync(Guid id,CancellationToken ct)
    {
        var target=ambiente??FugaTES.Aplicacao.Configuracao.AmbientesBanco.Dev110;
        await using var c=await source.OpenConnectionAsync(ct);
        await AcmPostgreSqlIdentityGuard.VerifyAsync(c,ct,expectedRole:target.PapelAcm,expectedDatabase:target.Banco);
        await using var tx=await c.BeginTransactionAsync(IsolationLevel.RepeatableRead,ct);
        try{await Settings(c,tx,false,ct);return await ReconciliationSource(c,tx,id,ct);}
        finally{await tx.RollbackAsync(CancellationToken.None);}
    }
    public async Task CommitReconciliationAsync(AcmGuardianReconciliationProof proof,CancellationToken ct)
    {
        var target=ambiente??FugaTES.Aplicacao.Configuracao.AmbientesBanco.Dev110;
        if(proof.OperationId==Guid.Empty||proof.Environment!=target.Nome||!proof.Actor.Authenticated)
            throw new InvalidOperationException("RECONCILIATION_PROOF_INVALID");
        await using var c=await source.OpenConnectionAsync(ct);
        await AcmPostgreSqlIdentityGuard.VerifyAsync(c,ct,expectedRole:target.PapelAcm,expectedDatabase:target.Banco);
        await using var tx=await c.BeginTransactionAsync(IsolationLevel.Serializable,ct);var committed=false;
        try
        {
            await Settings(c,tx,true,ct);var id=proof.Source.Snapshot.IntegrationId;
            await LockVersions(c,tx,id,proof.Source.Snapshot.Contract,ct);
            var current=await ReconciliationSource(c,tx,id,ct)??throw new InvalidOperationException("RECONCILIATION_SOURCE_MISSING");
            var now=await ServerNow(c,tx,ct);
            if(now<proof.ObservedUtc||now-proof.ObservedUtc>TimeSpan.FromMinutes(2)||
                current.Snapshot.Digest()!=proof.Source.Snapshot.Digest()||current.ProtocolId!=proof.Source.ProtocolId||
                AcmGuardianReconciliationPolicy.ExternalBlock(proof with{Source=current}) is not null)
                throw new InvalidOperationException("RECONCILIATION_PROOF_OR_STATE_CHANGED");
            var reference=proof.Desired.NumeroReferencia;var code=proof.Desired.Contrato.Codigo;var protocol=proof.Protocol?.Id;
            await using(var advisory=Cmd(c,tx,"select pg_advisory_xact_lock(hashtextextended(@reference,0))",id))
            {advisory.Parameters.AddWithValue("reference",reference);await advisory.ExecuteNonQueryAsync(ct);}
            await using(var collision=Cmd(c,tx,"""
                select exists(select 1 from fugates.contrato_sap_toledo_versao
                where integracao_id<>@id and (guardian_numero_referencia=@reference or guardian_protocolo_id=@protocol))
                """,id))
            {
                collision.Parameters.AddWithValue("reference",reference);collision.Parameters.AddWithValue("protocol",NpgsqlDbType.Bigint,(object?)protocol??DBNull.Value);
                if(await collision.ExecuteScalarAsync(ct) is true)throw new InvalidOperationException("RECONCILIATION_EXTERNAL_LINK_COLLISION");
            }
            // Audit first inside the same transaction: original errors/checkpoints remain immutable.
            var diagnostic=JsonSerializer.Serialize(new{proof.OperationId,proof.Actor.Sid,At=now,Environment=target.Nome,
                Contract=code,Reference=reference,ProtocolId=protocol,proof.Soap.SequencialContrato,
                ResponseHash=proof.Protocol?.ResponseHash,Warning=AcmGuardianReconciliationPolicy.Warning(proof.Protocol),
                Before=current.Snapshot,GuardianBusinessWrites=0,AttemptHistoryChanged=false});
            await using(var audit=Cmd(c,tx,"""
                insert into fugates.auditoria_integracao(id,integracao_id,evento,criada_em,worker,fencing_token,tentativa_id,correlation_id,diagnostico)
                values(@operation,@id,'ACM_GUARDIAN_REGISTRATION_RECONCILED',clock_timestamp(),@operator,@fence,@attempt,@correlation,@diagnostic)
                """,id))
            {
                audit.Parameters.AddWithValue("operation",proof.OperationId);audit.Parameters.AddWithValue("operator",proof.Actor.Sid);
                audit.Parameters.AddWithValue("fence",current.Snapshot.Fence);audit.Parameters.AddWithValue("attempt",NpgsqlDbType.Uuid,(object?)current.Snapshot.AttemptId??DBNull.Value);
                audit.Parameters.AddWithValue("correlation",current.Snapshot.CorrelationId);audit.Parameters.AddWithValue("diagnostic",diagnostic);
                if(await audit.ExecuteNonQueryAsync(ct)!=1)throw new InvalidOperationException("RECONCILIATION_AUDIT_FAILED");
            }
            await using(var h4=Cmd(c,tx,"""
                update fugates.contrato_sap_toledo_versao
                set guardian_numero_referencia=@reference,guardian_codigo_solicitado=@code,guardian_codigo_confirmado=@code,guardian_protocolo_id=@protocol
                where integracao_id=@id and versao=@version and fingerprint_sha256=@fingerprint
                  and (guardian_numero_referencia is null or guardian_numero_referencia=@reference)
                  and (guardian_codigo_solicitado is null or guardian_codigo_solicitado=@code)
                  and (guardian_codigo_confirmado is null or guardian_codigo_confirmado=@code)
                  and (guardian_protocolo_id is null or guardian_protocolo_id=@protocol)
                """,id))
            {
                h4.Parameters.AddWithValue("reference",reference);h4.Parameters.AddWithValue("code",code);
                h4.Parameters.AddWithValue("protocol",NpgsqlDbType.Bigint,(object?)protocol??DBNull.Value);
                h4.Parameters.AddWithValue("version",current.Version.Versao);h4.Parameters.AddWithValue("fingerprint",current.Version.FingerprintSha256);
                if(await h4.ExecuteNonQueryAsync(ct)!=1)throw new InvalidOperationException("RECONCILIATION_H4_CONFLICT");
            }
            await using(var journal=Cmd(c,tx,"""
                insert into fugates.projecao_resultado_fluxo_mvp
                (integracao_id,fluxo,status_funcional,etapa_funcional,resultado_funcional,protocolo_guardian,
                 erro_reprocessavel,erro_resultado_indeterminado,criado_em,atualizado_em)
                values(@id,'ACM_IN',@status,@stage,@metadata,@protocol,false,false,clock_timestamp(),clock_timestamp())
                on conflict(integracao_id) do update set status_funcional=excluded.status_funcional,etapa_funcional=excluded.etapa_funcional,
                resultado_funcional=excluded.resultado_funcional,protocolo_guardian=excluded.protocolo_guardian,
                erro_codigo=null,erro_categoria=null,erro_etapa=null,erro_reprocessavel=false,erro_resultado_indeterminado=false,
                decisao_funcional_pendente=null,atualizado_em=clock_timestamp()
                """,id))
            {
                journal.Parameters.AddWithValue("status",protocol is null?"AGUARDANDO_DEPENDENCIA_EXTERNA":"AGUARDANDO_CALLBACK");
                journal.Parameters.AddWithValue("stage",protocol is null?"R165U_PROTOCOL_BLOCKED":"R165U_CONFIRMED");
                journal.Parameters.AddWithValue("metadata",AcmGuardianReconciliationPolicy.Metadata(proof));
                journal.Parameters.AddWithValue("protocol",NpgsqlDbType.Text,(object?)protocol?.ToString(CultureInfo.InvariantCulture)??DBNull.Value);
                if(await journal.ExecuteNonQueryAsync(ct)!=1)throw new InvalidOperationException("RECONCILIATION_JOURNAL_FAILED");
            }
            await using(var integration=Cmd(c,tx,"""
                update fugates.integracao set estado=@state,fase_envio='RESULTADO_RECEBIDO',proxima_tentativa_em=null,
                    tipo_disparo_pendente=null,atualizado_em=clock_timestamp()
                where id=@id and estado=@before and fencing_token=@fence
                    and worker_proprietario is null and lease_expira_em is null
                """,id))
            {
                integration.Parameters.AddWithValue("state",protocol is null?"AGUARDANDO_ACAO_MANUAL":"CONCLUIDA");
                integration.Parameters.AddWithValue("before",current.Snapshot.State);integration.Parameters.AddWithValue("fence",current.Snapshot.Fence);
                if(await integration.ExecuteNonQueryAsync(ct)!=1)throw new InvalidOperationException("RECONCILIATION_CONCURRENT_CLAIM");
            }
            await tx.CommitAsync(ct);committed=true;
        }
        finally{await RollbackUnlessCommittedAsync(tx,committed,CancellationToken.None);}
    }
}
