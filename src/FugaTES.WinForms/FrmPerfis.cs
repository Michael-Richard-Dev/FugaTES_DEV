using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Seguranca;

namespace FugaTES.WinForms;

/// <summary>
/// Perfis e permissoes: o que cada um dos quatro perfis alcanca, e quem esta em cada um.
/// </summary>
/// <remarks>
/// <para>
/// A MATRIZ E DE LEITURA, e isso e o desenho e nao uma etapa que falta. O que cada perfil alcanca
/// vive em <see cref="PerfisAcesso"/>, no codigo, porque a lista de areas e a do MENU e o menu vem
/// do codigo. Se as duas vivessem separadas, acrescentar uma entrada no painel deixaria uma
/// permissao sem dono - e ninguem descobriria ate alguem reclamar de nao ver a tela nova.
/// </para>
/// <para>
/// O que se escolhe por usuario e QUAL perfil ele tem, e isso se faz na tela Usuarios, onde o
/// usuario ja e editado. Dois lugares gravando o mesmo campo divergem.
/// </para>
/// <para>
/// A COLUNA "Usuarios por perfil" E O MOTIVO DE ESTA TELA EXISTIR, e nao a matriz. A matriz
/// qualquer um deduz lendo o menu; o que ninguem sabe de cabeca e QUEM esta em cada perfil - e e
/// essa a pergunta de quem abre uma tela de permissoes.
/// </para>
/// </remarks>
public partial class FrmPerfis : Form
{
    private readonly RepositorioUsuariosPostgreSql repositorio;

    public FrmPerfis(RepositorioUsuariosPostgreSql? repositorio = null)
    {
        this.repositorio = repositorio ?? new RepositorioUsuariosPostgreSql();
        InitializeComponent();
        MontarMatriz();
        atualizar.Click += async (_, _) => await CarregarAsync();
        fechar.Click += (_, _) => Close();
        Shown += async (_, _) => await CarregarAsync();
    }

    /// <summary>
    /// Uma coluna por perfil, uma linha por area, marcada onde alcanca.
    /// </summary>
    /// <remarks>
    /// Montada a partir de <see cref="PerfisAcesso.Todos"/> e <see cref="PerfisAcesso.TodasAreas"/>,
    /// e nao escrita a mao: um perfil novo ou uma area nova aparecem aqui sem ninguem lembrar de
    /// mexer nesta tela. Tela de permissao que esquece uma permissao e pior do que nao existir.
    /// </remarks>
    private void MontarMatriz()
    {
        foreach (var p in PerfisAcesso.Todos)
            matriz.Columns.Add(new DataGridViewTextBoxColumn
            {
                Name = p,
                HeaderText = p,
                Width = 90,
                DefaultCellStyle = new DataGridViewCellStyle { Alignment = DataGridViewContentAlignment.MiddleCenter },
            });

        foreach (var area in PerfisAcesso.TodasAreas)
        {
            var celulas = new List<object> { PerfisAcesso.Nome(area) };
            foreach (var p in PerfisAcesso.Todos)
                celulas.Add(PerfisAcesso.Pode(p, area) ? "✓" : "");
            matriz.Rows.Add([.. celulas]);
        }
    }

    private async Task CarregarAsync()
    {
        atualizar.Enabled = false;
        situacao.Text = "Lendo usuários...";
        try
        {
            var snapshot = await repositorio.ListarAsync(CancellationToken.None);
            quem.Rows.Clear();

            foreach (var p in PerfisAcesso.Todos)
            {
                var doPerfil = snapshot.Usuarios
                    .Where(u => string.Equals(u.Perfil, p, StringComparison.Ordinal))
                    .Select(u => u.Ativo ? u.Login : u.Login + " (inativo)")
                    .ToList();
                quem.Rows.Add(p, doPerfil.Count == 0 ? "—" : string.Join(", ", doPerfil), doPerfil.Count);
            }

            // PERFIL FORA DA LISTA APARECE, em vez de sumir. Um valor que a restricao do banco
            // nao deveria deixar entrar so chega ali por escrita fora da tela - e esconder isso
            // deixaria um usuario sem acesso nenhum sem explicacao, porque PerfisAcesso.Areas
            // devolve Nenhuma para desconhecido.
            var estranhos = snapshot.Usuarios.Where(u => !PerfisAcesso.Conhecido(u.Perfil)).ToList();
            foreach (var grupo in estranhos.GroupBy(u => u.Perfil, StringComparer.Ordinal))
                quem.Rows.Add(grupo.Key + " (desconhecido)",
                    string.Join(", ", grupo.Select(u => u.Login)), grupo.Count());

            situacao.Text = estranhos.Count == 0
                ? $"{snapshot.Total} usuários nos {PerfisAcesso.Todos.Length} perfis."
                : $"{snapshot.Total} usuários. ATENÇÃO: {estranhos.Count} com perfil fora da lista — eles não acessam nada.";
        }
        catch (Exception erro)
        {
            quem.Rows.Clear();
            situacao.Text = "Não foi possível ler os usuários: " +
                (erro is InvalidOperationException ? erro.Message : erro.GetType().Name);
        }
        finally { if (!IsDisposed) atualizar.Enabled = true; }
    }
}
