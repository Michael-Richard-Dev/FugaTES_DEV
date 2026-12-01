using FugaTES.Aplicacao.Consultas.Seguranca;

namespace FugaTES.WinForms;

/// <summary>
/// Cadastro de usuarios do FugaTES: a lista real do ambiente, e o formulario de um usuario.
/// </summary>
/// <remarks>
/// <para>
/// SAO OS USUARIOS DO NOSSO BANCO, e nao do SAP. A tabela <c>fugates.usuario</c> existe so para
/// entrar no sistema; o SAP tem credencial propria, por outro caminho, e nada nesta tela a toca.
/// </para>
/// <para>
/// A SENHA NAO CHEGA AQUI. A lista traz login, nome e ativo — nunca a senha, que fica no servidor
/// (ver <see cref="UsuarioSistema"/>). Por isso o campo Senha aparece em branco mesmo ao escolher
/// um usuario existente: ele serve para DEFINIR uma senha nova, nunca para mostrar a atual. Uma
/// tela que exibisse a senha gravada a poria na memoria de toda estacao que abrisse a lista.
/// </para>
/// <para>
/// GRAVAR AINDA NAO E POSSIVEL, e o botao DIZ isso em vez de falhar no clique. O desktop nao tem
/// credencial de banco por desenho: ele pergunta a API privada, cuja identidade e somente leitura
/// e cuja transacao e <c>read only</c>. Escrever exige o caminho de comando — servico proprio,
/// papel com INSERT/UPDATE em <c>fugates.usuario</c> e autorizacao unitaria —, que e o mesmo molde
/// do reenvio MM e ainda nao existe para usuarios. Abrir escrita na API de leitura resolveria
/// rapido e desfaria a garantia que o nome do papel anuncia.
/// </para>
/// </remarks>
public partial class FrmUsuarios : Form
{
    /// <summary>
    /// Por que gravar esta indisponivel, por extenso. Vai no aviso do botao Salvar.
    /// </summary>
    internal const string MotivoSemEscrita =
        "Gravação indisponível: o desktop lê pela API privada, que é somente leitura. " +
        "Cadastrar exige o caminho de comando, que ainda não existe para usuários.";

    /// <summary>
    /// A versao curta, para a barra de situacao.
    /// </summary>
    /// <remarks>
    /// EXISTEM DUAS PORQUE A BARRA TEM LARGURA. A primeira versao desta tela punha o motivo
    /// inteiro no rodape: ele pedia 995px numa barra de 766 e saia cortado no meio de uma frase
    /// sobre o que nao da para fazer, que e o pior lugar possivel para um texto truncado. Quem
    /// acusou foi a conferencia de PreferredSize contra Size, a mesma que pegou o titulo do login.
    /// </remarks>
    internal const string MotivoCurto = "gravação indisponível nesta versão";

    private readonly Func<CancellationToken, Task<UsuariosSnapshot>> ler;
    private readonly BindingSource fonte = new();

    public FrmUsuarios(Func<CancellationToken, Task<UsuariosSnapshot>> ler)
    {
        this.ler = ler;
        InitializeComponent();

        grade.AutoGenerateColumns = false;
        grade.DataSource = fonte;
        grade.SelectionChanged += (_, _) => MostrarSelecionado();

        novo.Click += (_, _) => LimparFormulario();
        atualizar.Click += async (_, _) => await CarregarAsync();
        fechar.Click += (_, _) => Close();

        // O botao existe, fica visivel e explica a recusa. Esconde-lo faria a tela parecer
        // completa e deixaria a pergunta "onde salvo?" sem resposta; desabilita-lo sem dizer nada
        // faria parecer defeito.
        salvar.Enabled = false;
        var dica = new ToolTip(components!);
        dica.SetToolTip(salvar, MotivoSemEscrita);
        salvar.Click += (_, _) => MessageBox.Show(this, MotivoSemEscrita, "Usuários",
            MessageBoxButtons.OK, MessageBoxIcon.Information);

        Shown += async (_, _) => await CarregarAsync();
    }

    private async Task CarregarAsync()
    {
        atualizar.Enabled = false;
        situacao.Text = "Lendo usuários...";
        try
        {
            var snapshot = await ler(CancellationToken.None);
            fonte.DataSource = snapshot.Usuarios.ToList();
            situacao.Text = (snapshot.Total == 1 ? "1 usuário" : $"{snapshot.Total} usuários") + " · " + MotivoCurto;
            MostrarSelecionado();
        }
        catch (Exception erro)
        {
            // O CODIGO VAI PARA A TELA, como no login: "indisponivel" sozinho faria o operador
            // procurar a senha dele para resolver um problema de binding ou de perfil.
            fonte.DataSource = new List<UsuarioSistema>();
            situacao.Text = "Não foi possível ler os usuários: " +
                Autenticacao.AutenticadorUsuarioApiPrivada.Codigo(erro);
        }
        finally { if (!IsDisposed) atualizar.Enabled = true; }
    }

    private void MostrarSelecionado()
    {
        if (grade.CurrentRow?.DataBoundItem is not UsuarioSistema escolhido) return;
        login.Text = escolhido.Login;
        nome.Text = escolhido.Nome;
        ativo.Checked = escolhido.Ativo;
        senha.Text = string.Empty;   // nunca ha senha para mostrar; ver o comentario da classe
    }

    private void LimparFormulario()
    {
        login.Clear();
        nome.Clear();
        senha.Clear();
        ativo.Checked = true;
        login.Focus();
    }
}
