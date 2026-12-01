#nullable enable
namespace FugaTES.WinForms;
partial class FrmUsuarios
{
    private System.ComponentModel.IContainer? components;
    private DataGridView grade=null!;
    private TextBox login=null!;
    private TextBox nome=null!;
    private TextBox senha=null!;
    private CheckBox ativo=null!;
    private ComboBox perfil=null!;
    private Button novo=null!;
    private Button salvar=null!;
    private Button atualizar=null!;
    private Button fechar=null!;
    private Label situacao=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}

    private static Label Rotulo(string texto)=>new(){Text=texto,AutoSize=false,Dock=DockStyle.Fill,
        TextAlign=ContentAlignment.MiddleLeft,Font=new Font("Segoe UI",9.5F,FontStyle.Bold)};

    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="Usuários — FugaTES";
        ClientSize=new Size(940,580);
        MinimumSize=new Size(820,520);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);

        var raiz=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(16),ColumnCount=1,RowCount=4};
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,46));   // titulo
        raiz.RowStyles.Add(new RowStyle(SizeType.Percent,100));   // grade
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,222));  // formulario
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,44));   // rodape
        raiz.Controls.Add(new Label{Text="Usuários",Dock=DockStyle.Fill,Font=new Font("Segoe UI",16F,FontStyle.Bold)},0,0);

        // A grade NAO tem coluna de senha, e isso nao e esquecimento: a senha nao chega ate aqui.
        // Ver o comentario em UsuarioSistema.
        grade=new DataGridView{Name="grade",Dock=DockStyle.Fill,ReadOnly=true,AllowUserToAddRows=false,
            AllowUserToDeleteRows=false,AllowUserToResizeRows=false,MultiSelect=false,
            SelectionMode=DataGridViewSelectionMode.FullRowSelect,AutoGenerateColumns=false,
            RowHeadersVisible=false,BackgroundColor=Color.White,BorderStyle=BorderStyle.FixedSingle};
        grade.Columns.Add(new DataGridViewTextBoxColumn{Name="Login",HeaderText="Login",DataPropertyName="Login",Width=200});
        grade.Columns.Add(new DataGridViewTextBoxColumn{Name="Nome",HeaderText="Nome",DataPropertyName="Nome",
            AutoSizeMode=DataGridViewAutoSizeColumnMode.Fill});
        grade.Columns.Add(new DataGridViewTextBoxColumn{Name="Perfil",HeaderText="Perfil",DataPropertyName="Perfil",Width=90});
        grade.Columns.Add(new DataGridViewCheckBoxColumn{Name="Ativo",HeaderText="Ativo",DataPropertyName="Ativo",Width=70});
        raiz.Controls.Add(grade,0,1);

        var caixa=new GroupBox{Text="Cadastro",Dock=DockStyle.Fill,Padding=new Padding(10,6,10,6)};
        var form=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=4,RowCount=4};
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,90));
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,55));
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,90));
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,45));
        for(var i=0;i<4;i++)form.RowStyles.Add(new RowStyle(SizeType.Absolute,44));

        login=new TextBox{Name="login",Dock=DockStyle.Fill,MaxLength=100,Margin=new Padding(0,8,12,8)};
        nome=new TextBox{Name="nome",Dock=DockStyle.Fill,MaxLength=120,Margin=new Padding(0,8,12,8)};
        senha=new TextBox{Name="senha",Dock=DockStyle.Fill,MaxLength=200,UseSystemPasswordChar=true,Margin=new Padding(0,8,12,8)};
        ativo=new CheckBox{Name="ativo",Text="Ativo",Dock=DockStyle.Fill,Checked=true,Margin=new Padding(0,8,12,8)};
        // A lista de perfis vem do codigo, de PerfisAcesso.Todos: ela e a MESMA que a restricao do
        // banco aceita, e digitar livre so serviria para o INSERT falhar com nome de restricao.
        perfil=new ComboBox{Name="perfil",Dock=DockStyle.Fill,DropDownStyle=ComboBoxStyle.DropDownList,Margin=new Padding(0,8,12,8)};
        perfil.Items.AddRange([..FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Todos]);

        form.Controls.Add(Rotulo("Login"),0,0);   form.Controls.Add(login,1,0);
        form.Controls.Add(Rotulo("Nome"),2,0);    form.Controls.Add(nome,3,0);
        form.Controls.Add(Rotulo("Senha"),0,1);   form.Controls.Add(senha,1,1);
        form.Controls.Add(Rotulo("Perfil"),2,1); form.Controls.Add(perfil,3,1);
        form.Controls.Add(ativo,1,2);

        var botoes=new FlowLayoutPanel{Dock=DockStyle.Fill,FlowDirection=FlowDirection.LeftToRight,Margin=new Padding(0,4,0,0)};
        novo=new Button{Name="novo",Text="Novo",Width=120,Height=32,Margin=new Padding(0,0,8,0)};
        salvar=new Button{Name="salvar",Text="Salvar",Width=120,Height=32,Margin=new Padding(0,0,8,0)};
        atualizar=new Button{Name="atualizar",Text="Atualizar lista",Width=140,Height=32};
        botoes.Controls.Add(novo);botoes.Controls.Add(salvar);botoes.Controls.Add(atualizar);
        form.Controls.Add(botoes,1,3);form.SetColumnSpan(botoes,3);

        caixa.Controls.Add(form);
        raiz.Controls.Add(caixa,0,2);

        var rodape=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=2,RowCount=1};
        rodape.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
        rodape.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,130));
        situacao=new Label{Name="situacao",Dock=DockStyle.Fill,AutoSize=false,TextAlign=ContentAlignment.MiddleLeft};
        fechar=new Button{Name="fechar",Text="Fechar",Width=120,Height=34,Anchor=AnchorStyles.Right};
        rodape.Controls.Add(situacao,0,0);rodape.Controls.Add(fechar,1,0);
        raiz.Controls.Add(rodape,0,3);

        Controls.Add(raiz);
        CancelButton=fechar;
    }
}
