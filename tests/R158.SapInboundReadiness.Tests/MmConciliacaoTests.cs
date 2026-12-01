using System.Collections.Concurrent;
using FugaTES.Aplicacao.Contratos.Mm;
using FugaTES.Aplicacao.Modelos.Mm;
using FugaTES.Aplicacao.Servicos.Mm;
namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A conciliacao do MM: fechar uma linha com o protocolo que JA EXISTE no Guardian.
///
/// Cada teste aqui tem um erro real de 30/11/2026 por tras. As linhas presas dos tres QAS
/// nasceram de um GRANT UPDATE por coluna que faltava ao papel MM: o POST saia, o protocolo
/// nascia, e o UPDATE do FecharAsync morria com 42501 dentro de um catch - deixando a linha
/// afirmando "Reservado antes do POST" sobre um resultado que existia. Para fecha-las sem
/// reenviar (reenvio cria um SEGUNDO protocolo) foi preciso casar linha e protocolo, e cada
/// forma de casar errado abaixo aconteceu de fato, na ferramenta que fez isso manualmente.
/// </summary>
public class MmConciliacaoTests
{
    private const string Ambiente="QAS130";

    private sealed class Registro:IRegistroProtocolosMm
    {
        public readonly ConcurrentDictionary<string,RegistroProtocoloMm> Linhas=new();
        public int Conciliacoes;
        public Task<IReadOnlyList<RegistroProtocoloMm>> LerAsync(CancellationToken ct)
            =>Task.FromResult<IReadOnlyList<RegistroProtocoloMm>>(Linhas.Values.ToArray());
        public Task<bool> TentarReservarAsync(RegistroProtocoloMm reserva,CancellationToken ct)
            =>Task.FromResult(Linhas.TryAdd(reserva.Chave,reserva));
        public Task FecharAsync(Guid id,string chave,ResultadoProtocoloMm resultado,CancellationToken ct)
        {Linhas[chave]=Linhas[chave] with{Estado=resultado.Estado,Http=resultado.Http,ProtocoloId=resultado.ProtocoloId};return Task.CompletedTask;}
        public Task ConciliarAsync(string chave,long protocoloId,string mensagem,CancellationToken ct)
        {
            Interlocked.Increment(ref Conciliacoes);
            // O Http fica NULO: nao houve status medido. E o que a coluna conciliado_em registra.
            Linhas[chave]=Linhas[chave] with{Estado=EstadoProtocoloMm.Criado,Http=null,ProtocoloId=protocoloId,Mensagem=mensagem};
            return Task.CompletedTask;
        }
    }

    private sealed class Leitura(Func<long,ProtocoloMmLido?> responder):ILeituraProtocoloMmGuardian
    {
        public int Chamadas;
        public Task<ProtocoloMmLido?> ConsultarAsync(long protocoloId,CancellationToken ct)
        {Interlocked.Increment(ref Chamadas);return Task.FromResult(responder(protocoloId));}
    }

    private static RegistroProtocoloMm Presa(string pedido,string item)
        =>new(Guid.NewGuid(),"3000/"+pedido+"/"+item,pedido,item,"3011","{}",new string('A',64),
              EstadoProtocoloMm.Indeterminado,null,null,"Reservado antes do POST; aguarda resultado comprovado.",
              DateTimeOffset.UtcNow);

    private static (Registro,ConciliacaoProtocoloMm) Montar(Func<long,ProtocoloMmLido?> guardian,params RegistroProtocoloMm[] linhas)
    {
        var registro=new Registro();
        foreach(var linha in linhas)registro.Linhas[linha.Chave]=linha;
        return (registro,new ConciliacaoProtocoloMm(registro,new Leitura(guardian),Ambiente));
    }

    private static ProtocoloMmLido Protocolo(long id,string pedido,string item,string ambiente=Ambiente,int estado=843)
        =>new(id,MapeadorProtocoloMm.Referencia(pedido),ambiente,item,estado);

    [Fact]
    public async Task Conciliates_and_leaves_http_null_because_no_status_was_ever_observed()
    {
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10"),Presa("4500000014","10"));
        var r=await caso.ConciliarAsync("4500000014","10",143,default);
        Assert.True(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_GRAVADA",r.Codigo);
        var linha=registro.Linhas["3000/4500000014/10"];
        Assert.Equal(EstadoProtocoloMm.Criado,linha.Estado);
        Assert.Equal(143,linha.ProtocoloId);
        // O PONTO DO INCREMENTO 009M1: criada, com protocolo, e SEM http inventado.
        Assert.Null(linha.Http);
        Assert.Contains("HTTP nao observado",linha.Mensagem);
        Assert.Contains("143",linha.Mensagem);
    }

    [Fact]
    public async Task Refuses_a_protocol_from_another_environment_because_order_numbers_collide()
    {
        // ISTO ACONTECEU: QAS120 e QAS130 tinham ambos o pedido 4500000050 preso. A referencia
        // ("OC"+pedido) nao tem o ambiente, entao casar por ela atribuiria o protocolo de um a
        // linha do outro - e nada recusaria, porque os dois existem no mesmo Guardian.
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000050","10",ambiente:"QAS120"),Presa("4500000050","10"));
        var r=await caso.ConciliarAsync("4500000050","10",182,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_AMBIENTE_DIVERGENTE",r.Codigo);
        Assert.Contains("QAS120",r.Mensagem);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_a_protocol_from_another_item_of_the_same_order()
    {
        // ISTO ACONTECEU: o protocolo 145 foi devolvido para o item 10 E para o item 20 do pedido
        // 4500000013, porque a referencia tambem nao tem o item. Conciliar aquilo gravaria o
        // protocolo de um item no outro, e o UNIQUE de protocolo_id so acusaria na segunda linha.
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000013","10"),Presa("4500000013","20"));
        var r=await caso.ConciliarAsync("4500000013","20",145,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_ITEM_DIVERGENTE",r.Codigo);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_when_the_additional_field_of_the_item_is_absent_instead_of_matching_anything()
    {
        // Campo 1009 ausente nao e "serve para qualquer item": e falta de informacao, e recusa.
        var (registro,caso)=Montar(id=>new ProtocoloMmLido(id,MapeadorProtocoloMm.Referencia("4500000013"),Ambiente,"",843),
                                   Presa("4500000013","10"));
        var r=await caso.ConciliarAsync("4500000013","10",145,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_ITEM_DIVERGENTE",r.Codigo);
        Assert.Contains("<vazio>",r.Mensagem);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_a_state_that_is_not_the_one_the_ACM_reconciliation_also_demands()
    {
        // O 843 nao e numero escolhido aqui: e o mesmo criterio do AcmGuardianReconciliation.
        // Na primeira conferencia real o campo estava sendo apenas IMPRESSO, sem guarda nenhuma.
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10",estado:900),Presa("4500000014","10"));
        var r=await caso.ConciliarAsync("4500000014","10",143,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_ESTADO_NAO_CONCILIAVEL",r.Codigo);
        Assert.Contains("900",r.Mensagem);
        Assert.Contains("843",r.Mensagem);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_a_reference_that_belongs_to_another_order()
    {
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000099","10"),Presa("4500000014","10"));
        var r=await caso.ConciliarAsync("4500000014","10",143,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_REFERENCIA_DIVERGENTE",r.Codigo);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task A_404_is_absence_and_refuses_without_writing()
    {
        var (registro,caso)=Montar(_=>null,Presa("4500000030","10"));
        var r=await caso.ConciliarAsync("4500000030","10",999,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_PROTOCOLO_INEXISTENTE",r.Codigo);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task An_inconclusive_read_is_not_absence_and_the_cause_survives_in_the_message()
    {
        // A LICAO DO DIA, em forma de teste. Um catch que troca a causa por um rotulo generico
        // escondeu por semanas, em tres ambientes, o 42501 que impedia o MM de gravar desfecho.
        // Aqui a leitura falha, a conciliacao recusa, e o tipo e a mensagem do erro CHEGAM a quem
        // le - 401 e 403 nao sao "nao existe".
        var registro=new Registro();
        registro.Linhas["3000/4500000014/10"]=Presa("4500000014","10");
        var caso=new ConciliacaoProtocoloMm(registro,
            new Leitura(_=>throw new HttpRequestException("MM_PROTOCOL_READ_HTTP_403")),Ambiente);
        var r=await caso.ConciliarAsync("4500000014","10",143,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_LEITURA_NAO_CONCLUSIVA",r.Codigo);
        Assert.Contains("HttpRequestException",r.Mensagem);
        Assert.Contains("403",r.Mensagem);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_a_line_that_already_has_a_measured_outcome()
    {
        // Sobrescrever um desfecho MEDIDO por um LIDO seria perder a unica medicao que existe.
        var fechada=Presa("4500000031","10") with{Estado=EstadoProtocoloMm.Criado,Http=200,ProtocoloId=200,Mensagem="Protocolo Guardian confirmado."};
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000031","10"),fechada);
        var r=await caso.ConciliarAsync("4500000031","10",201,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_LINHA_NAO_PENDENTE",r.Codigo);
        Assert.Equal(0,registro.Conciliacoes);
        Assert.Equal(200,registro.Linhas["3000/4500000031/10"].ProtocoloId);
    }

    [Fact]
    public async Task Refuses_a_protocol_already_written_in_another_line_and_names_that_line()
    {
        // O protocolo_id e UNIQUE no banco. Deixar para o banco acusar daria violacao de indice,
        // que fala de constraint e nao diz a quem o id pertence.
        var outra=Presa("4500000012","10") with{Estado=EstadoProtocoloMm.Criado,ProtocoloId=144,Http=null};
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10"),Presa("4500000014","10"),outra);
        var r=await caso.ConciliarAsync("4500000014","10",144,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_PROTOCOLO_EM_USO",r.Codigo);
        Assert.Contains("4500000012",r.Mensagem);
        Assert.Equal(0,registro.Conciliacoes);
    }

    [Fact]
    public async Task Refuses_a_line_that_does_not_exist_and_never_reads_the_guardian()
    {
        var registro=new Registro();
        var leitura=new Leitura(id=>Protocolo(id,"4500000014","10"));
        var caso=new ConciliacaoProtocoloMm(registro,leitura,Ambiente);
        var r=await caso.ConciliarAsync("4500000014","10",143,default);
        Assert.False(r.Conciliado);
        Assert.Equal("MM_CONCILIACAO_LINHA_INEXISTENTE",r.Codigo);
        // Nao chega a chamar o Guardian: sem linha, nao ha o que conciliar.
        Assert.Equal(0,leitura.Chamadas);
    }

    [Fact]
    public async Task Refuses_a_protocol_id_that_is_not_positive_and_never_reads_the_guardian()
    {
        var registro=new Registro();
        registro.Linhas["3000/4500000014/10"]=Presa("4500000014","10");
        var leitura=new Leitura(id=>Protocolo(id,"4500000014","10"));
        var caso=new ConciliacaoProtocoloMm(registro,leitura,Ambiente);
        foreach(var id in new long[]{0,-1})
        {
            var r=await caso.ConciliarAsync("4500000014","10",id,default);
            Assert.False(r.Conciliado);
            Assert.Equal("MM_CONCILIACAO_PROTOCOLO_INVALIDO",r.Codigo);
        }
        Assert.Equal(0,leitura.Chamadas);
    }

    [Fact]
    public async Task Preview_runs_the_four_checks_and_writes_nothing()
    {
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10"),Presa("4500000014","10"));
        var r=await caso.ConferirAsync("4500000014","10",143,default);
        Assert.True(r.Conciliado);
        // "PRONTA" e nao "GRAVADA": passaria nao e gravado. Um codigo so para os dois faria a tela
        // dizer que conciliou quando so conferiu.
        Assert.Equal("MM_CONCILIACAO_PRONTA",r.Codigo);
        Assert.Equal(0,registro.Conciliacoes);
        Assert.Equal(EstadoProtocoloMm.Indeterminado,registro.Linhas["3000/4500000014/10"].Estado);
    }

    [Theory]
    // Cada caso e uma recusa real. O que este teste prova nao e a recusa - os outros ja provam -,
    // e que a PREVIA e a GRAVACAO chegam a MESMA conclusao. Previa que aprova o que a gravacao
    // recusa, ou o contrario, e pior que nao ter previa: o operador decide com base nela.
    [InlineData("QAS120","10",843,"MM_CONCILIACAO_AMBIENTE_DIVERGENTE")]
    [InlineData("QAS130","20",843,"MM_CONCILIACAO_ITEM_DIVERGENTE")]
    [InlineData("QAS130","10",900,"MM_CONCILIACAO_ESTADO_NAO_CONCILIAVEL")]
    public async Task Preview_and_write_never_disagree(string ambienteProtocolo,string itemProtocolo,int estado,string esperado)
    {
        ProtocoloMmLido Responder(long id)=>new(id,MapeadorProtocoloMm.Referencia("4500000014"),ambienteProtocolo,itemProtocolo,estado);
        var (r1,previa)=Montar(Responder,Presa("4500000014","10"));
        var (r2,gravacao)=Montar(Responder,Presa("4500000014","10"));
        var a=await previa.ConferirAsync("4500000014","10",143,default);
        var b=await gravacao.ConciliarAsync("4500000014","10",143,default);
        Assert.Equal(esperado,a.Codigo);
        Assert.Equal(a.Codigo,b.Codigo);
        Assert.Equal(a.Mensagem,b.Mensagem);
        Assert.False(a.Conciliado);
        Assert.False(b.Conciliado);
        Assert.Equal(0,r1.Conciliacoes);
        Assert.Equal(0,r2.Conciliacoes);
    }

    [Fact]
    public async Task The_operator_is_recorded_because_the_line_asserts_something_nobody_else_saw()
    {
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10"),Presa("4500000014","10"));
        const string sid="S-1-5-21-1111111111-2222222222-3333333333-1001";
        var r=await caso.ConciliarAsync("4500000014","10",143,default,sid);
        Assert.True(r.Conciliado);
        Assert.Contains("Operador: "+sid,registro.Linhas["3000/4500000014/10"].Mensagem);
        Assert.Contains("HTTP nao observado",registro.Linhas["3000/4500000014/10"].Mensagem);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("com\nquebra")]
    public async Task An_unusable_operator_is_left_out_instead_of_written_into_the_record(string operador)
    {
        // Operador vazio, em branco ou com caractere de controle NAO entra. A mensagem e um campo
        // conferido pelo banco (<=400, sem controle); e um registro sem autor e melhor que um
        // registro com autor ilegivel, que pareceria identificar alguem.
        var (registro,caso)=Montar(id=>Protocolo(id,"4500000014","10"),Presa("4500000014","10"));
        var r=await caso.ConciliarAsync("4500000014","10",143,default,operador);
        Assert.True(r.Conciliado);
        Assert.DoesNotContain("Operador:",registro.Linhas["3000/4500000014/10"].Mensagem);
    }

    [Fact]
    public void The_identity_fields_are_the_ones_the_sending_path_writes()
    {
        // A MESMA REGRA EM DUAS COPIAS E O JEITO CONHECIDO DE UMA FICAR PARA TRAS. Este teste
        // falha se alguem mudar o numero de um campo no Montar sem mudar a constante que a
        // conciliacao compara - que foi exatamente o risco de os numeros serem literais ali.
        var linha=new PedidoCompraMmLeitura("3000","4500000014","10","NB","3011","9000019","000090000",1,"UN","20009167","05","{}",new DateOnly(2026,11,18));
        var pedido=MapeadorProtocoloMm.Montar(linha,"https://exemplo.invalid/retorno",Ambiente);
        var campos=pedido.DadosProtocoloPreCadastro.CamposAdicionais;
        Assert.Equal("OC4500000014",pedido.DadosProtocoloPreCadastro.NumeroReferencia);
        Assert.Equal(MapeadorProtocoloMm.Referencia("4500000014"),pedido.DadosProtocoloPreCadastro.NumeroReferencia);
        Assert.Equal(Ambiente,campos.Single(c=>c.Numero==MapeadorProtocoloMm.CampoAmbiente).Valor);
        Assert.Equal("10",campos.Single(c=>c.Numero==MapeadorProtocoloMm.CampoItem).Valor);
        Assert.Equal("4500000014",campos.Single(c=>c.Numero==MapeadorProtocoloMm.CampoPedido).Valor);
    }
}
