using System.Text.Json;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Modelos.Mm;
namespace FugaTES.Aplicacao.Servicos.Mm;
/// <summary>Mesmo contrato de protocolo do SD; sem alterar as regras ou tipos SD/ACM.</summary>
public static class MapeadorProtocoloMm
{
    public static string SourceHash(PedidoCompraMmLeitura linha)
        => Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(JsonSerializer.Serialize(linha))));
    public static string Codigo(string value)
    {
        if(string.IsNullOrWhiteSpace(value)||value.Length>30||!Regex.IsMatch(value,"^[A-Za-z0-9._-]+$",RegexOptions.CultureInvariant))
            throw new InvalidOperationException("MM_CODIGO_INVALIDO");
        return value.All(char.IsAsciiDigit)?(value.TrimStart('0') is {Length:>0} n?n:"0"):value;
    }
    public static string ChaveNatural(PedidoCompraMmLeitura linha)
        => linha.Empresa+"/"+Codigo(linha.Pedido)+"/"+Codigo(linha.Item);
    /// <summary>
    /// O QUE IDENTIFICA UMA LINHA DENTRO DO GUARDIAN - e por que esta num lugar so.
    ///
    /// O numeroReferencia e "OC" + pedido: nao tem o ambiente e NAO TEM O ITEM. Um protocolo so
    /// se liga a uma linha pelos tres juntos - referencia, campo 1006 (ambiente) e campo 1009
    /// (item). Em 30/11/2026, numa varredura dos protocolos do QAS130, cada um dos dois que
    /// faltava produziu um erro proprio: sem o 1006, o protocolo de um ambiente seria atribuido a
    /// linha do outro, porque os pedidos COLIDEM entre ambientes - QAS120 e QAS130 tinham ambos o
    /// 4500000050; sem o 1009, o protocolo 145 foi devolvido para o item 10 E para o item 20 do
    /// pedido 4500000013, e conciliar aquilo gravaria o protocolo de um item no outro.
    ///
    /// Estes numeros eram literais no corpo do Montar. Quem CONCILIA precisa exatamente dos
    /// mesmos, e a mesma regra em duas copias e o jeito conhecido de uma delas ficar para tras -
    /// ver o historico do diretorio de estado em MmRetryPolicyFile, que custou quatro partidas
    /// recusadas por isso.
    /// </summary>
    public const int CampoPedido=1005, CampoItem=1009;
    /// <summary>O campo do ambiente, que ja tinha lugar proprio. Aqui so para ficarem juntos.</summary>
    public static int CampoAmbiente=>Configuracao.CampoAmbienteGuardian.Numero;
    /// <summary>A referencia como ela e MONTADA no envio - a mesma que a conciliacao compara.</summary>
    public static string Referencia(string pedido)=>"OC"+Codigo(pedido);
    /// <param name="ambiente">
    /// O nome do ambiente deste processo - "DEV110" ou "QAS120" - para o campo adicional 1006.
    /// Obrigatorio: ver CampoAmbienteGuardian e a doc de MapeadorProtocoloSd.Montar.
    /// </param>
    public static ProtocoloPreCadastroMmRequest Montar(PedidoCompraMmLeitura linha,string urlParaRetorno,string ambiente)
    {
        ArgumentNullException.ThrowIfNull(linha);
        if(linha.Empresa!="3000"||linha.Centro is not("3011" or "3008")||linha.EstadoSap!="05"||linha.Quantidade<0)
            throw new InvalidOperationException("MM_ITEM_FORA_DO_ESCOPO");
        if(!Uri.TryCreate(urlParaRetorno,UriKind.Absolute,out var url)||url.Scheme!="https"||url.UserInfo.Length!=0||url.Fragment.Length!=0)
            throw new InvalidOperationException("MM_CALLBACK_INVALIDO");
        var pedido=Codigo(linha.Pedido);var item=Codigo(linha.Item);
        if(pedido=="0"||item=="0"||!pedido.All(char.IsAsciiDigit)||!item.All(char.IsAsciiDigit))throw new InvalidOperationException("MM_PEDIDO_ITEM_INVALIDO");
        var nomeAmbiente=FugaTES.Aplicacao.Configuracao.CampoAmbienteGuardian.Exigir(ambiente);
        var material=Codigo(linha.Material);var fornecedor=Codigo(linha.Fornecedor);
        if(material=="0"||fornecedor=="0"||fornecedor.Length>20)throw new InvalidOperationException("MM_CADASTRO_INVALIDO");
        // O 1006 era "0" e passou a levar o AMBIENTE em 07/11/2026 - ver CampoAmbienteGuardian.
        return new(new(urlParaRetorno),new(0,material,fornecedor,new CampoAdicionalGuardianSet26[]
        {new(1000,"E"),new(1001,linha.Centro),new(1002,"0"),new(1003,"0"),new(1004,"0"),
         new(CampoPedido,pedido),new(CampoAmbiente,nomeAmbiente),new(1007,"0"),new(1008,"0"),new(CampoItem,item)}) { NumeroReferencia = Referencia(pedido) });
    }
    public static string Serializar(ProtocoloPreCadastroMmRequest request)=>JsonSerializer.Serialize(request,new JsonSerializerOptions(JsonSerializerDefaults.Web));
}
