using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Seguranca;

namespace FugaTES.WinForms;

/// <summary>
/// Cadastro de usuarios do FugaTES: a lista real do ambiente, e o formulario de um usuario.
/// </summary>
/// <remarks>
/// <para>
/// SAO OS USUARIOS DO NOSSO BANCO, e nao do SAP. A tabela <c>fugates.usuario</c> existe so para
/// alguem entrar no sistema; o SAP tem credencial propria, por outro caminho, e nada nesta tela a
/// toca.
/// </para>
/// <para>
/// LE E GRAVA PELA CONEXAO DIRETA, no mesmo molde das telas de SD e MM - tunel, papel proprio do
/// ambiente e conferencia de identidade antes do primeiro comando. Em 01/12/2026 esta tela nasceu
/// lendo pela API privada e com o Salvar desabilitado, porque eu tinha tomado "o desktop nao tem
/// credencial de banco" por regra do sistema quando e regra apenas do caminho do login. Pela
/// conexao direta ela funciona nos quatro ambientes assim que o papel existir, sem depender de
/// release de servidor.
/// </para>
/// <para>
/// A SENHA GRAVADA NUNCA E LIDA. A lista traz login, nome e ativo; o campo Senha serve para
/// DEFINIR uma nova e fica em branco mesmo ao escolher um usuario existente. Deixa-lo em branco
/// ao salvar MANTEM a senha atual - sem essa regra, abrir alguem para corrigir o nome apagaria a
/// senha dele sem ninguem pedir.
/// </para>
/// </remarks>
public partial class FrmUsuarios : Form
{
    private readonly RepositorioUsuariosPostgreSql repositorio;
    private readonly BindingSource fonte = new();

    public FrmUsuarios(RepositorioUsuariosPostgreSql? repositorio = null)
    {
        this.repositorio = repositorio ?? new RepositorioUsuariosPostgreSql();
        InitializeComponent();

        grade.AutoGenerateColumns = false;
        grade.DataSource = fonte;
        grade.SelectionChanged += (_, _) => MostrarSelecionado();

        novo.Click += (_, _) => LimparFormulario();
        atualizar.Click += async (_, _) => await CarregarAsync();
        salvar.Click += async (_, _) => await SalvarAsync();
        fechar.Click += (_, _) => Close();

        Shown += async (_, _) => await CarregarAsync();
    }

    private async Task CarregarAsync()
    {
        Ocupado(true);
        situacao.Text = "Lendo usuários...";
        try
        {
            var snapshot = await repositorio.ListarAsync(CancellationToken.None);
            fonte.DataSource = snapshot.Usuarios.ToList();
            situacao.Text = snapshot.Total == 1 ? "1 usuário" : $"{snapshot.Total} usuários";
            MostrarSelecionado();
        }
        catch (Exception erro)
        {
            // O MOTIVO VAI PARA A TELA. "Indisponivel" sozinho faria o operador procurar a propria
            // senha para resolver falta de perfil, de credencial ou de grant - e os tres tem
            // solucoes diferentes. USUARIO_PERFIL_BANCO_AUSENTE, USUARIO_PAPEL_INVALIDO e
            // USUARIO_BANCO_SQLSTATE_42501 dizem exatamente o que falta.
            fonte.DataSource = new List<UsuarioSistema>();
            situacao.Text = "Não foi possível ler os usuários: " + Motivo(erro);
        }
        finally { Ocupado(false); }
    }

    private async Task SalvarAsync()
    {
        var escolhido = new UsuarioSistema(login.Text.Trim(), nome.Text.Trim(), ativo.Checked,
            perfil.SelectedItem as string ?? string.Empty);
        Ocupado(true);
        situacao.Text = "Gravando...";
        try
        {
            var feito = await repositorio.SalvarAsync(escolhido, senha.Text, CancellationToken.None);
            senha.Clear();   // a senha digitada nao fica na tela depois de gravada
            await CarregarAsync();
            situacao.Text = feito;
        }
        catch (ArgumentException erro)
        {
            // Falta de campo e erro do operador, e nao do sistema: vai como aviso, sem codigo.
            situacao.Text = erro.Message;
            MessageBox.Show(this, erro.Message, "Usuários", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        catch (Exception erro)
        {
            situacao.Text = "Não foi possível gravar: " + Motivo(erro);
            MessageBox.Show(this, situacao.Text, "Usuários", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally { Ocupado(false); }
    }

    private static string Motivo(Exception erro)
        => erro is InvalidOperationException ? erro.Message : erro.GetType().Name;

    private void Ocupado(bool sim)
    {
        if (IsDisposed) return;
        atualizar.Enabled = !sim;
        salvar.Enabled = !sim;
        novo.Enabled = !sim;
    }

    private void MostrarSelecionado()
    {
        if (grade.CurrentRow?.DataBoundItem is not UsuarioSistema escolhido) return;
        login.Text = escolhido.Login;
        nome.Text = escolhido.Nome;
        ativo.Checked = escolhido.Ativo;
        perfil.SelectedItem = escolhido.Perfil;
        senha.Text = string.Empty;   // nunca ha senha para mostrar; ver o comentario da classe
    }

    private void LimparFormulario()
    {
        login.Clear();
        nome.Clear();
        senha.Clear();
        ativo.Checked = true;
        // ADMIN nao e o padrao do formulario vazio: o mais poderoso nunca deve ser o que sai por
        // descuido. Quem precisa de ADMIN escolhe ADMIN.
        perfil.SelectedItem = FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Acm;
        login.Focus();
    }
}
