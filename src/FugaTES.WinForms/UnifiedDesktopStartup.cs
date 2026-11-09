using FugaTES.WinForms.Monitor;

namespace FugaTES.WinForms;

public static class UnifiedDesktopStartup
{
    public static void Run(string[] args)
    {
        // UM UNIFICADO POR VEZ NESTA SESSAO DO WINDOWS, e o nome do mutex NAO foi tocado.
        //
        // Ele se chama "...DEV110" de quando havia um ambiente so, mas e UNICO para as tres
        // pastas: abrir o do QAS130 com o do DEV110 aberto e recusado. Isso NAO e so um nome
        // velho, e por isso nao virou "um mutex por ambiente" numa passada de rotulo:
        //
        //   a ponta LOCAL do tunel de leitura e 127.0.0.1:18761 para TODOS os ambientes
        //   (LeituraPrivadaIngressos.PortaLocal, "fixa por desenho"). Dois unificados abertos
        //   disputariam essa porta, e o segundo poderia encontrar o tunel do primeiro ja ali -
        //   com binding SSH legitimo, so que apontando para a porta remota do OUTRO ambiente.
        //   Quem decide se isso e seguro e uma analise que ainda nao foi feita, e afrouxar a
        //   tranca antes dela seria trocar um incomodo por um cruzamento silencioso.
        //
        // O que muda aqui e so a MENSAGEM, que afirmava DEV110 sem saber qual estava aberto.
        using var single=new Mutex(false,"Local\\FugaTES.Unified.DEV110");
        bool acquired;
        try{acquired=single.WaitOne(0);}catch(AbandonedMutexException){acquired=true;}
        if(!acquired)
        {
            MessageBox.Show(
                $"Já há um FugaTES unificado aberto nesta sessão do Windows, e só um roda por vez.\r\n\r\n"+
                $"Feche o que está aberto antes de abrir o {Runtime.AmbienteDesktop.Nome}.",
                "FugaTES");
            return;
        }
        try
        {
            using var session=UnifiedDesktopSession.Load(AppContext.BaseDirectory);
            using var shell=new PainelInicialForm(unified:session);
            if(args.Length==2 && args[0]=="--validate-ui" && Path.IsPathFullyQualified(args[1]))
                shell.Shown+=async(_,_)=>await UnifiedDesktopVisualCheck.RunAsync(shell,session,args[1]);
            Application.Run(shell);
        }
        finally{single.ReleaseMutex();}
    }
}
