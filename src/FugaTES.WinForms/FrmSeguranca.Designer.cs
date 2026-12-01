#nullable enable
namespace FugaTES.WinForms;
partial class FrmSeguranca
{
    private System.ComponentModel.IContainer? components;
    private Button usuarios=null!;
    private Button perfis=null!;
    private Button voltar=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}
    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="Segurança — FugaTES";
        ClientSize=new Size(620,320);
        MinimumSize=new Size(520,320);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);
        var layout=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(24),ColumnCount=1,RowCount=4};
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,60));
        for(var i=0;i<2;i++)layout.RowStyles.Add(new RowStyle(SizeType.Percent,50f));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));
        layout.Controls.Add(new Label{Text="Segurança",Dock=DockStyle.Fill,Font=new Font("Segoe UI",18F,FontStyle.Bold)},0,0);
        usuarios=new Button{Name="usuarios",Text="Usuários",TabIndex=0,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        perfis=new Button{Name="perfis",Text="Perfis e permissões",TabIndex=1,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        layout.Controls.Add(usuarios,0,1);layout.Controls.Add(perfis,0,2);
        voltar=new Button{Name="voltar",Text="Voltar",TabIndex=2,Anchor=AnchorStyles.Right|AnchorStyles.Bottom,Width=120,Height=34};
        layout.Controls.Add(voltar,0,3);
        Controls.Add(layout);CancelButton=voltar;
    }
}
