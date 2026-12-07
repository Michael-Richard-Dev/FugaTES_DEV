using System.Text.Json;
using FugaTES.Aplicacao.Servicos.ManualRetry;

namespace FugaTES.Callback.Http.ManualRetry;

// One server-owned deployment profile. No business authorization is inferred from legacy settings.
public sealed record AcmManualRetryCommandProfile
{
    public string BaseConfigurationFile { get; init; } = "";
    public string CredentialFile { get; init; } = "";
    public string ApprovalsFile { get; init; } = "";
    public string Passfile { get; init; } = "";
    public string OperatorSid { get; init; } = "";
    public string WorkerIdentity { get; init; } = "";
    public string? NormalConfigurationFile { get; init; }
    // Optional read-and-reconcile surface; never authorizes Guardian business writes.
    public string? GuardianReconciliationFile { get; init; }
    // Explicit administrative wake-up of one already committed command.
    public Guid? ResumeCommittedCommandId { get; init; }

    /// <summary>
    /// R163: arquivo restrito com as credenciais Guardian (Email/Password/Signature), lido por
    /// PrivateCommandFile com privateContent:true — isto e, modo 0600, sem symlink, dono
    /// conferido e fora do diretorio do release.
    ///
    /// Existe para tirar o segredo da variavel de ambiente do processo, hoje legivel por
    /// qualquer processo do mesmo usuario via /proc/&lt;pid&gt;/environ. Compativel com
    /// systemd LoadCredential=, cujo destino em $CREDENTIALS_DIRECTORY ja satisfaz essas regras.
    ///
    /// Opcional: enquanto for nulo, o host continua lendo do ambiente exatamente como antes.
    /// </summary>
    public string? GuardianSecretsFile { get; init; }
    // Optional, separate SAP-weighing authorizations. Null keeps the existing command surface unchanged.
    public string? ToledoSapRetryApprovalsFile { get; init; }
    public string? ToledoSapOperatorWindowFile { get; init; }
    public string? Contract { get; init; }
    public string? Item { get; init; }

    /// <summary>
    /// O AMBIENTE DESTE SERVICO DE COMANDOS, que decide a PORTA em que ele escuta.
    ///
    /// Ate 10/11/2026 a porta era o literal 18763, em sete lugares, e havia um servico so - o do
    /// DEV110. O botao "Reenviar" do desktop do QAS120 apontava, por construcao, para o servico do
    /// DEV: passando pelas guardas de perfil, reprocessaria contra o banco do DEV110.
    ///
    /// NULO VALE DEV110, e isso preserva o que esta no ar: o perfil instalado hoje foi escrito
    /// antes deste campo e nao o declara. Recusar perfil sem ele pararia producao na proxima
    /// publicacao para ganhar rigor.
    ///
    /// O nome nao basta: <see cref="ComandoRetryIngressos.ParConfere"/> confere o declarado contra
    /// o banco que a configuracao de runtime realmente aponta, pela mesma razao do par
    /// (banco, papel).
    /// </summary>
    public string? Ambiente { get; init; }

    public void Validate(IReadOnlyList<AcmRetryApproval> approvals)
    {
        if (!System.Text.RegularExpressions.Regex.IsMatch(OperatorSid, @"\AS-1-5-21-[0-9]+-[0-9]+-[0-9]+-[0-9]+\z") ||
            !AcmManualRetryPolicy.Evidence(WorkerIdentity) || WorkerIdentity.Length > 120 ||
            new[] { BaseConfigurationFile, CredentialFile, ApprovalsFile, Passfile }.Any(p =>
                string.IsNullOrWhiteSpace(p) || !Path.IsPathFullyQualified(p) || p.Any(char.IsControl)) ||
            new[] { BaseConfigurationFile, CredentialFile, ApprovalsFile, Passfile }.Distinct(StringComparer.Ordinal).Count() != 4)
            throw new InvalidOperationException("ACM_COMMAND_PROFILE_INVALID");
        // O ambiente declarado tem de estar na tabela. Nulo vale DEV110 - ver o campo.
        if (FugaTES.Aplicacao.Configuracao.ComandoRetryIngressos.Por(Ambiente) is null)
            throw new InvalidOperationException("ACM_COMMAND_ENVIRONMENT_REJECTED");
        if ((Contract is null && Item is not null) || (Contract is not null &&
            (Contract.Length == 0 || !Contract.All(char.IsAsciiDigit) || Item is not null&&!AcmManualRetryPolicy.Evidence(Item))))
            throw new InvalidOperationException("ACM_COMMAND_SCOPE_INVALID");
        if (approvals.Count > 1 || approvals.Select(a => a.IntegrationId).Distinct().Count() != approvals.Count)
            throw new InvalidOperationException("ACM_COMMAND_APPROVALS_AMBIGUOUS");
        if(ResumeCommittedCommandId is {} resume && (resume==Guid.Empty || approvals.Count!=1 ||
            !approvals[0].RecoverLatestPending || approvals[0].AllowedStage!=AcmRetryStage.SoapOnly))
            throw new InvalidOperationException("ACM_COMMAND_RESUME_NOMINAL_SCOPE_REQUIRED");
        foreach (var a in approvals)
        {
            if(!a.RecoverLatestPending&&a.AllowedStage!=AcmRetryStage.SoapOnly&&!AcmManualRetryPolicy.Evidence(Item))throw new InvalidOperationException("ACM_COMMAND_SCOPE_INVALID");
            if((a.RecoverLatestPending||a.AllowedStage==AcmRetryStage.SoapOnly)&&(a.ExpectedVersion<=0||a.ExpectedReceivedUtc is null||a.ExpectedReceivedUtc.Value.Offset!=TimeSpan.Zero||
                a.AllowedStage!=AcmRetryStage.SoapOnly))throw new InvalidOperationException("ACM_COMMAND_PENDING_SCOPE_INVALID");
            if (string.IsNullOrWhiteSpace(NormalConfigurationFile) || !Path.IsPathFullyQualified(NormalConfigurationFile) || NormalConfigurationFile.Any(char.IsControl) || Contract is null || a.Contract != Contract || a.Item != Item || a.OperatorSid != OperatorSid ||
                a.IntegrationId == Guid.Empty || !a.Homologated || !a.ExecutionAuthorized || !a.ExclusiveWorker ||
                !AcmManualRetryPolicy.Hash(a.Fingerprint) || !AcmManualRetryPolicy.Hash(a.ObservedSnapshotDigest) ||
                !AcmManualRetryPolicy.Evidence(a.AuthorizationReference) || !AcmManualRetryPolicy.Evidence(a.BusinessOriginEvidence) ||
                a.UntilUtc <= a.NotBeforeUtc || (a.RecoverLatestPending ? a.AllowedStage!=AcmRetryStage.SoapOnly : a.AllowedStage is not (AcmRetryStage.SoapThenRest or AcmRetryStage.RestOnly or AcmRetryStage.SoapOnly)) ||
                (a.AllowedStage == AcmRetryStage.RestOnly && !AcmManualRetryPolicy.Hash(a.ContractMappingHash)))
                throw new InvalidOperationException("ACM_COMMAND_APPROVAL_SCOPE_INVALID");
        }
    }

    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        PropertyNameCaseInsensitive = false,
        UnmappedMemberHandling = System.Text.Json.Serialization.JsonUnmappedMemberHandling.Disallow,
        Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter() }
    };
}

public sealed class StaticAcmRetryApprovals : IAcmRetryApprovals
{
    readonly IReadOnlyDictionary<Guid, AcmRetryApproval> approvals;
    public StaticAcmRetryApprovals(AcmManualRetryCommandProfile profile, IReadOnlyList<AcmRetryApproval> values)
    {
        profile.Validate(values);
        approvals = values.ToDictionary(a => a.IntegrationId);
    }
    public Task<AcmRetryApproval?> ResolveAsync(AcmRetryActor actor, Guid integrationId, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        return Task.FromResult(actor.Authenticated && approvals.TryGetValue(integrationId, out var value) && value.OperatorSid == actor.Sid ? value : null);
    }
}

