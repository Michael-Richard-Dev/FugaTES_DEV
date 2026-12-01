#nullable enable
namespace FugaTES.WinForms;
partial class FrmPerfis
{
    private System.ComponentModel.IContainer? components;
    private DataGridView matriz=null!;
    private DataGridView quem=null!;
    private Label situacao=null!;
    private Button atualizar=null!;
    private Button fechar=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}

    private static DataGridView Grade()=>new(){Dock=DockStyle.Fill,ReadOnly=true,AllowUserToAddRows=false,
        AllowUserToDeleteRows=false,AllowUserToResizeRows=false,MultiSelect=false,
        SelectionMode=DataGridViewSelectionMode.FullRowSelect,AutoGenerateColumns=false,
        RowHeadersVisible=false,BackgroundColor=Color.White,BorderStyle=BorderStyle.FixedSingle};

    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="Perfis e permissões — FugaTES";
        ClientSize=new Size(940,620);
        MinimumSize=new Size(820,560);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);

        var raiz=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(16),ColumnCount=1,RowCount=6};
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,46));   // titulo
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,44));   // explicacao
        raiz.RowStyles.Add(new RowStyle(SizeType.Percent,58));    // matriz
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,30));   // rotulo de quem
        raiz.RowStyles.Add(new RowStyle(SizeType.Percent,42));    // quem
        raiz.RowStyles.Add(new RowStyle(SizeType.Absolute,46));   // rodape
        raiz.Controls.Add(new Label{Text="Perfis e permissões",Dock=DockStyle.Fill,
            Font=new Font("Segoe UI",16F,FontStyle.Bold)},0,0);

        // A EXPLICACAO FICA NA TELA, e nao so no codigo. Quem abre isto espera poder marcar
        // caixinhas; dizer de saida que a matriz e fixa evita a pergunta e a tentativa.
        raiz.Controls.Add(new Label{
            // DUAS LINHAS EXPLICITAS, e nao uma frase longa deixada quebrar sozinha: a conferencia
            // de corte compara PreferredSize com Size e nao entende quebra automatica, entao uma
            // frase de 906px num rotulo de 902 vira alerta toda vez - e alerta que se ignora por
            // habito deixa de ser alerta.
            Text="O que cada perfil alcança é definido no código do FugaTES, e não se edita aqui."
                +Environment.NewLine
                +"O que se escolhe por usuário, na tela Usuários, é QUAL perfil ele tem.",
            Dock=DockStyle.Fill,AutoSize=false,TextAlign=ContentAlignment.MiddleLeft,
            ForeColor=Color.FromArgb(90,90,90)},0,1);

        matriz=Grade();
        matriz.Name="matriz";
        matriz.Columns.Add(new DataGridViewTextBoxColumn{Name="Area",HeaderText="Área do menu",
            AutoSizeMode=DataGridViewAutoSizeColumnMode.Fill});
        raiz.Controls.Add(matriz,0,2);

        raiz.Controls.Add(new Label{Text="Usuários por perfil",Dock=DockStyle.Fill,
            Font=new Font("Segoe UI",10F,FontStyle.Bold)},0,3);

        quem=Grade();
        quem.Name="quem";
        quem.Columns.Add(new DataGridViewTextBoxColumn{Name="Perfil",HeaderText="Perfil",Width=110});
        quem.Columns.Add(new DataGridViewTextBoxColumn{Name="Usuarios",HeaderText="Usuários",
            AutoSizeMode=DataGridViewAutoSizeColumnMode.Fill});
        quem.Columns.Add(new DataGridViewTextBoxColumn{Name="Quantos",HeaderText="Quantos",Width=80});
        raiz.Controls.Add(quem,0,4);

        var rodape=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=3,RowCount=1};
        rodape.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
        rodape.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,150));
        rodape.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,130));
        situacao=new Label{Name="situacao",Dock=DockStyle.Fill,AutoSize=false,TextAlign=ContentAlignment.MiddleLeft};
        atualizar=new Button{Name="atualizar",Text="Atualizar",Width=140,Height=34,Anchor=AnchorStyles.Right};
        fechar=new Button{Name="fechar",Text="Fechar",Width=120,Height=34,Anchor=AnchorStyles.Right};
        rodape.Controls.Add(situacao,0,0);rodape.Controls.Add(atualizar,1,0);rodape.Controls.Add(fechar,2,0);
        raiz.Controls.Add(rodape,0,5);

        Controls.Add(raiz);
        CancelButton=fechar;
    }
}
