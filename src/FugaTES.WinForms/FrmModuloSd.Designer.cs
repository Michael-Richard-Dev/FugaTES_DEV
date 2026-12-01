#nullable enable
namespace FugaTES.WinForms;
partial class FrmModuloSd
{
    private System.ComponentModel.IContainer? components;
    private Button ordemVenda=null!;
    private Button pesagem=null!;
    private Button voltar=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}
    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="SD — FugaTES";
        ClientSize=new Size(620,320);
        MinimumSize=new Size(520,320);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);
        var layout=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(24),ColumnCount=1,RowCount=4};
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,60));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent,50));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent,50));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));
        layout.Controls.Add(new Label{Text="SD",Dock=DockStyle.Fill,Font=new Font("Segoe UI",18F,FontStyle.Bold)},0,0);
        ordemVenda=new Button{Name="ordemVenda",Text="Ordem de venda",TabIndex=0,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        pesagem=new Button{Name="pesagem",Text="Pesagem",TabIndex=1,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        layout.Controls.Add(ordemVenda,0,1);layout.Controls.Add(pesagem,0,2);
        voltar=new Button{Name="voltar",Text="Voltar",TabIndex=2,Anchor=AnchorStyles.Right|AnchorStyles.Bottom,Width=120,Height=34};
        layout.Controls.Add(voltar,0,3);
        Controls.Add(layout);CancelButton=voltar;
    }
}
