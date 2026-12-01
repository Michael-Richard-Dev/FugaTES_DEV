#nullable enable
namespace FugaTES.WinForms;
partial class FrmModuloAcm
{
    private System.ComponentModel.IContainer? components;
    private Button contrato=null!;
    private Button protocolo=null!;
    private Button pesagem=null!;
    private Button voltar=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}
    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="ACM — FugaTES";
        ClientSize=new Size(620,380);
        MinimumSize=new Size(520,380);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);
        var layout=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(24),ColumnCount=1,RowCount=5};
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,60));
        for(var i=0;i<3;i++)layout.RowStyles.Add(new RowStyle(SizeType.Percent,100f/3));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));
        layout.Controls.Add(new Label{Text="ACM",Dock=DockStyle.Fill,Font=new Font("Segoe UI",18F,FontStyle.Bold)},0,0);
        contrato=new Button{Name="contrato",Text="Contrato",TabIndex=0,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        protocolo=new Button{Name="protocolo",Text="Protocolo",TabIndex=1,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        pesagem=new Button{Name="pesagem",Text="Pesagem",TabIndex=2,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        layout.Controls.Add(contrato,0,1);layout.Controls.Add(protocolo,0,2);layout.Controls.Add(pesagem,0,3);
        voltar=new Button{Name="voltar",Text="Voltar",TabIndex=3,Anchor=AnchorStyles.Right|AnchorStyles.Bottom,Width=120,Height=34};
        layout.Controls.Add(voltar,0,4);
        Controls.Add(layout);CancelButton=voltar;
    }
}
