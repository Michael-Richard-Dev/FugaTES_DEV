using FugaTES.Callback.Http;
using Npgsql;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A separacao entre "o banco foi embora" e "este erro vai doer igual na proxima tentativa", no
/// receptor do Guardian.
/// </summary>
/// <remarks>
/// <para>
/// O QUE ESTES TESTES PROTEGEM e o que custou 31 horas de receptor fora do ar. Em 02/12/2026, as
/// 06:31:18 UTC, o PostgreSQL encerrou as conexoes dos tres receptores da VM com 57P01. A excecao
/// subiu pelo BackgroundService e o StopHost do .NET derrubou o host INTEIRO, inclusive o endpoint
/// HTTP das pesagens. Como o processo encerra com codigo 0, o systemd nao o trouxe de volta.
/// </para>
/// <para>
/// A LINHA E ESTREITA DOS DOIS LADOS. Engolir de menos devolve o defeito: um 57P01 nao retentado
/// derruba o receptor de novo no proximo reinicio de banco. Engolir DEMAIS e pior e mais silencioso:
/// um erro de permissao retentado para sempre deixa um servico "no ar" que nunca processa nada, e
/// ninguem vai olhar um servico que o systemd diz estar ativo. Por isso 42501 fica de fora - foi
/// exatamente um "permission denied for table" que escondeu o MM_GUARDIAN_FALHA por tres horas em
/// 01/12/2026.
/// </para>
/// </remarks>
public sealed class ToledoSapRetornoQuedaDeBancoTests
{
    /// <summary>O erro do dia: encerramento administrativo das conexoes.</summary>
    [Fact]
    public void O_57P01_que_derrubou_os_tres_receptores_e_queda()
        => Assert.True(ToledoSapReturnWorker.EhQuedaDoBanco(Postgres("57P01")));

    /// <summary>
    /// A classe inteira do SQLSTATE, e nao so o codigo do dia: 57P02 e a queda do servidor e 57P03
    /// e o servidor ainda subindo - os dois aparecem no MESMO reinicio, conforme o momento em que
    /// a reconexao acontece. Reconhecer so o 57P01 deixaria a reconexao morrer na segunda volta.
    /// </summary>
    [Theory]
    [InlineData("57P02")]
    [InlineData("57P03")]
    [InlineData("08006")] // falha na conexao
    [InlineData("08003")] // conexao nao existe mais
    [InlineData("53300")] // servidor sem conexoes sobrando
    public void As_outras_quedas_da_mesma_familia_tambem_contam(string sqlState)
        => Assert.True(ToledoSapReturnWorker.EhQuedaDoBanco(Postgres(sqlState)));

    /// <summary>
    /// Nao chegou a falar com o servidor - socket recusado, nome que nao resolve. Sem SQLSTATE,
    /// mas e queda igual: o banco nao esta la.
    /// </summary>
    [Fact]
    public void Falha_de_socket_sem_sqlstate_e_queda()
        => Assert.True(ToledoSapReturnWorker.EhQuedaDoBanco(new NpgsqlException("connection refused")));

    /// <summary>
    /// ESTES NAO. Permissao, tabela que nao existe, divisao por zero e violacao de unicidade nao
    /// passam com o tempo: retenta-los faria o servico girar em falso para sempre. Eles continuam
    /// subindo e derrubando o host, como antes - um servico parado e visivel; um servico ativo que
    /// nao faz nada, nao.
    /// </summary>
    [Theory]
    [InlineData("42501")] // insufficient_privilege
    [InlineData("42P01")] // undefined_table
    [InlineData("23505")] // unique_violation
    [InlineData("22012")] // division_by_zero
    public void Erro_que_vai_doer_igual_na_proxima_nao_e_queda(string sqlState)
        => Assert.False(ToledoSapReturnWorker.EhQuedaDoBanco(Postgres(sqlState)));

    /// <summary>
    /// As guardas do proprio fluxo - fence rejeitado, auditoria que nao gravou, escopo invalido -
    /// sao InvalidOperationException e NAO sao queda de banco. Engoli-las esconderia uma disputa
    /// de concorrencia atras de uma espera.
    /// </summary>
    [Fact]
    public void Guarda_do_fluxo_nao_e_queda()
        => Assert.False(ToledoSapReturnWorker.EhQuedaDoBanco(
            new InvalidOperationException("TOLEDO_SAP_RECOVERY_FENCE_REJECTED")));

    /// <summary>O cancelamento do desligamento tem caminho proprio, antes deste.</summary>
    [Fact]
    public void Cancelamento_nao_e_queda()
        => Assert.False(ToledoSapReturnWorker.EhQuedaDoBanco(new OperationCanceledException()));

    /// <summary>
    /// PostgresException com o SQLSTATE pedido. O construtor publico exige os campos do protocolo;
    /// so o SqlState importa aqui.
    /// </summary>
    private static PostgresException Postgres(string sqlState)
        => new(messageText: "teste", severity: "FATAL", invariantSeverity: "FATAL", sqlState: sqlState);
}
