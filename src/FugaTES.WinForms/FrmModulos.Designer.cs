#nullable enable
namespace FugaTES.WinForms;
partial class FrmModulos
{
    private System.ComponentModel.IContainer? components;
    private Button acm=null!;
    private Button mm=null!;
    private Button sd=null!;
    private Button voltar=null!;
    protected override void Dispose(bool disposing){if(disposing)components?.Dispose();base.Dispose(disposing);}
    private void InitializeComponent()
    {
        components=new System.ComponentModel.Container();
        Text="Módulos — FugaTES";
        ClientSize=new Size(620,380);
        MinimumSize=new Size(520,380);
        StartPosition=FormStartPosition.CenterParent;
        Font=new Font("Segoe UI",10F);
        var layout=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(24),ColumnCount=1,RowCount=5};
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,60));
        for(var i=0;i<3;i++)layout.RowStyles.Add(new RowStyle(SizeType.Percent,100f/3));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));
        layout.Controls.Add(new Label{Text="Módulos",Dock=DockStyle.Fill,Font=new Font("Segoe UI",18F,FontStyle.Bold)},0,0);
        acm=new Button{Name="acm",Text="ACM",TabIndex=0,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        mm=new Button{Name="mm",Text="MM",TabIndex=1,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        sd=new Button{Name="sd",Text="SD",TabIndex=2,Dock=DockStyle.Fill,Margin=new Padding(0,4,0,4)};
        layout.Controls.Add(acm,0,1);layout.Controls.Add(mm,0,2);layout.Controls.Add(sd,0,3);
        voltar=new Button{Name="voltar",Text="Voltar",TabIndex=3,Anchor=AnchorStyles.Right|AnchorStyles.Bottom,Width=120,Height=34};
        layout.Controls.Add(voltar,0,4);
        Controls.Add(layout);CancelButton=voltar;
    }
}
