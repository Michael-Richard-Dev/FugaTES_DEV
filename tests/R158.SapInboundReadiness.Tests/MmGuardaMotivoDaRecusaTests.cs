using System.Reflection;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Modelos.Mm;
using FugaTES.Infraestrutura.Mm;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A recusa do guarda de documentos do MM diz QUAL condicao falhou, e continua passando pelo
/// filtro do worker.
/// </summary>
/// <remarks>
/// <para>
/// O QUE CUSTOU: em 02/12/2026 o motor do MM do QAS130 entrou em laco de reinicio recusando o
/// documento de observacao. Ao fim de 6178 tentativas em dois dias o journal so tinha
/// "MM_VM_OBSERVATION_DOCUMENT_REJECTED" - um codigo para mais de trinta condicoes diferentes -,
/// e descobrir qual delas exigiria mudar o codigo ou abrir o banco.
/// </para>
/// <para>
/// O FILTRO DO WORKER E O QUE TORNA ISTO FRAGIL. O catch do MmLinuxWorker so registra a mensagem
/// quando ela casa com <c>^[A-Z][A-Z0-9_]{3,80}$</c> - de proposito, para texto cru com cadeia de
/// conexao ou resposta do SAP nunca chegar ao journal. Um motivo novo e comprido empurraria a
/// mensagem alem de 81 caracteres, ela seria descartada como "pode conter dado sensivel", e a
/// recusa voltaria a nao dizer nada. Silenciosamente. Por isso o teste percorre TODOS os motivos,
/// e nao uma amostra.
/// </para>
/// </remarks>
public sealed class MmGuardaMotivoDaRecusaTests
{
    /// <summary>O filtro do catch do MmLinuxWorker, copiado dali.</summary>
    private static readonly Regex FiltroDoWorker = new("^[A-Z][A-Z0-9_]{3,80}$", RegexOptions.CultureInvariant);

    private static readonly (string Nome, string Valor)[] TodosOsMotivos =
        typeof(MmSnapshotDocumentGuard.Motivos)
            .GetFields(BindingFlags.Public | BindingFlags.Static | BindingFlags.FlattenHierarchy)
            .Where(f => f is { IsLiteral: true, IsInitOnly: false } && f.FieldType == typeof(string))
            .Select(f => (f.Name, (string)f.GetRawConstantValue()!))
            .ToArray();

    public static TheoryData<string, string> Motivos()
    {
        var dados = new TheoryData<string, string>();
        foreach (var (nome, valor) in TodosOsMotivos) dados.Add(nome, valor);
        return dados;
    }

    /// <summary>Se nao ha motivo nenhum, os testes abaixo passariam sem provar nada.</summary>
    [Fact]
    public void Ha_motivos_declarados()
        => Assert.True(TodosOsMotivos.Length >= 30,
            $"Esperava os motivos do guarda; achei {TodosOsMotivos.Length}.");

    /// <summary>
    /// O TESTE QUE IMPORTA: a mensagem inteira - codigo mais motivo - cabe no filtro do worker.
    /// Falhando aqui, aquele motivo chegaria ao journal como "(mensagem nao registrada)".
    /// </summary>
    [Theory]
    [MemberData(nameof(Motivos))]
    public void Cada_motivo_sobrevive_ao_filtro_do_worker(string nome, string valor)
    {
        var mensagem = MmSnapshotDocumentGuard.Mensagem(valor);
        Assert.True(FiltroDoWorker.IsMatch(mensagem),
            $"O motivo {nome} produz \"{mensagem}\" ({mensagem.Length} caracteres), que o worker "
            + "descarta. Encurte o nome: o limite da mensagem inteira e 81 caracteres.");
    }

    /// <summary>
    /// Dois motivos com o MESMO texto deixariam duas condicoes indistinguiveis no journal - de
    /// volta ao problema, so que em menor escala e mais dificil de notar.
    /// </summary>
    [Fact]
    public void Nenhum_motivo_se_repete()
    {
        var repetidos = TodosOsMotivos.GroupBy(m => m.Valor, StringComparer.Ordinal)
            .Where(g => g.Count() > 1)
            .Select(g => g.Key + ": " + string.Join(", ", g.Select(x => x.Nome)))
            .ToArray();
        Assert.True(repetidos.Length == 0, "Motivos repetidos — " + string.Join(" | ", repetidos));
    }

    /// <summary>
    /// O CONTRATO DE FORA NAO MUDOU. O DevUnifiedReadApi casa por PREFIXO com este codigo, e o
    /// monitor, a mensagem ao operador e os testes de isolamento casam com ele por igualdade.
    /// Mexer no codigo quebraria os quatro de uma vez.
    /// </summary>
    [Fact]
    public void O_codigo_do_protocolo_continua_o_mesmo()
        => Assert.Equal("MM_VM_OBSERVATION_DOCUMENT_REJECTED", MmSnapshotDocumentGuard.Codigo);

    [Theory]
    [MemberData(nameof(Motivos))]
    public void A_mensagem_comeca_pelo_codigo(string nome, string valor)
        => Assert.StartsWith(MmSnapshotDocumentGuard.Codigo,
            MmSnapshotDocumentGuard.Mensagem(valor), StringComparison.Ordinal);

    // --- a recusa de verdade ------------------------------------------------------------------

    /// <summary>Uma recusa real nomeia a condicao, e nao so o codigo.</summary>
    [Fact]
    public void Host_errado_nomeia_o_host()
    {
        var erro = Assert.Throws<InvalidOperationException>(
            () => MmSnapshotDocumentGuard.Validate(new MmPurchaseOrderSnapshot { Host = "outra-maquina" }));

        Assert.Equal(MmSnapshotDocumentGuard.Mensagem(MmSnapshotDocumentGuard.Motivos.Host), erro.Message);
    }

    /// <summary>
    /// E a SEGUNDA condicao nomeia a segunda - prova de que a separacao das cadeias "||" manteve
    /// a ordem original, e nao que todas passaram a cair no primeiro motivo.
    /// </summary>
    [Fact]
    public void Intervalo_errado_nomeia_o_intervalo()
    {
        var erro = Assert.Throws<InvalidOperationException>(
            () => MmSnapshotDocumentGuard.Validate(
                new MmPurchaseOrderSnapshot { Host = "vm-fugatesbio", IntervalSeconds = 60 }));

        Assert.Equal(MmSnapshotDocumentGuard.Mensagem(MmSnapshotDocumentGuard.Motivos.Intervalo), erro.Message);
    }

    /// <summary>
    /// O GUARDA NAO FICOU MAIS RIGIDO. Separar trinta condicoes de cadeias "||" em "if" seguidos
    /// e mecanico, mas uma negacao trocada no caminho recusaria documento bom - e o sintoma seria
    /// este motor parando de ler, que e justamente o que estamos consertando.
    ///
    /// Um snapshot recem-criado, so com o host certo, JA PASSA: os estados padrao estao nas duas
    /// listas permitidas e nao ha registro nenhum a conferir.
    /// </summary>
    [Fact]
    public void Snapshot_novo_com_o_host_certo_continua_sendo_aceito()
        => MmSnapshotDocumentGuard.Validate(new MmPurchaseOrderSnapshot { Host = "vm-fugatesbio" });

    /// <summary>
    /// A TERCEIRA condicao nomeia a terceira. Com host e intervalo certos, quem recusa e o estado
    /// - prova de que a ordem original sobreviveu a separacao.
    /// </summary>
    [Fact]
    public void Estado_fora_da_lista_nomeia_o_estado()
    {
        var erro = Assert.Throws<InvalidOperationException>(
            () => MmSnapshotDocumentGuard.Validate(
                new MmPurchaseOrderSnapshot { Host = "vm-fugatesbio", State = "MM_INVENTADO" }));

        Assert.Equal(MmSnapshotDocumentGuard.Mensagem(MmSnapshotDocumentGuard.Motivos.Estado), erro.Message);
    }

    /// <summary>E a quarta, a quarta: o estado do Guardian so e olhado depois do estado do MM.</summary>
    [Fact]
    public void Estado_do_guardian_fora_da_lista_nomeia_o_guardian()
    {
        var erro = Assert.Throws<InvalidOperationException>(
            () => MmSnapshotDocumentGuard.Validate(
                new MmPurchaseOrderSnapshot { Host = "vm-fugatesbio", GuardianState = "MM_GUARDIAN_INVENTADO" }));

        Assert.Equal(MmSnapshotDocumentGuard.Mensagem(MmSnapshotDocumentGuard.Motivos.EstadoGuardian), erro.Message);
    }
}
