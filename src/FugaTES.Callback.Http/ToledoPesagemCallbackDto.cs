using System.Globalization;
using System.Numerics;
using System.Text.Json;
using System.Text.RegularExpressions;
using FugaTES.Aplicacao.Modelos.Recebimento;

namespace FugaTES.Callback.Http;

public sealed record ToledoPesagemCallbackDto(string SistemaBalanca,string DataPesagem,DateTime DataPesagemLocal,
    string TipoPesagem,string IdPesagem,string Centro,string Material,decimal PesoBruto,decimal PesoTara,
    decimal PesoAntesDesconto,decimal PesoAposDesconto,IReadOnlyList<ToledoQualidadeCallbackDto> Qualidades,
    IReadOnlyList<ToledoItemPesagemCallbackDto> Pesagens,string DocumentoJson)
{
    /// <summary>
    /// Formatos de data do Guardian. Os MESMOS que o fluxo SD ja aceita (LeitorDevolutivaSd):
    ///
    ///   automatico : "11/3/2026 9:23:54 AM"   - mes/dia, SEM zero a esquerda, com AM/PM
    ///   manual     : "03/11/2026 08:30:44"    - dia/mes, com zero a esquerda, 24 horas
    ///
    /// "M" e "d" aceitam um OU dois digitos; "MM" e "dd" exigem dois. Era essa a falha: a lista
    /// anterior so tinha "MM/dd", e a pesagem 0020345, de 3 de novembro de 2026, foi recusada
    /// porque o dia veio como "3". O mesmo defeito ja tinha derrubado a pesagem 0020340 no lado
    /// do SD, em 02/11/2026 - dois receptores, a mesma lista incompleta.
    ///
    /// Cada ordem aparece so com o seu tipo de relogio, e isso e deliberado: e o relogio que
    /// desfaz a ambiguidade. Juntar as duas faria "03/04/2026 10:00:00" virar 3 de abril ou 4 de
    /// marco conforme a ordem da lista, em silencio.
    /// </summary>
    private static readonly string[] FormatosData=
        ["M/d/yyyy h:mm:ss tt","M/d/yyyy hh:mm:ss tt","d/M/yyyy H:mm:ss","d/M/yyyy HH:mm:ss"];

    private static readonly Regex Digits=new("^[0-9]+$",RegexOptions.CultureInvariant);
    private static readonly Regex DecimalText=new("^[0-9]+(?:\\.[0-9]+)?$",RegexOptions.CultureInvariant);

    public PesagemToledoRecebida Mapear()=>new("TOLEDO",Centro,IdPesagem,DataPesagemLocal,DocumentoJson)
    {
        Material=Material,
        Itens=Pesagens.Select(i=>new ItemPesagemToledoRecebido(i.Indice,i.NrIndiceTotal,i.ContratoACM,i.IdParceiro,i.DocumentoJson)).ToArray()
    };

    public static ToledoPesagemCallbackDto Deserializar(JsonElement root)
    {
        var fields=Fields(root);
        var system=Text(fields,"SistemaBalanca",true)!;
        if(!string.Equals(system,"Toledo",StringComparison.OrdinalIgnoreCase))throw Invalid("SistemaBalanca");
        var date=Text(fields,"DataPesagem",true)!;
        if(!DateTime.TryParseExact(date,FormatosData,
            CultureInfo.InvariantCulture,DateTimeStyles.None,out var parsedDate))throw Invalid("DataPesagem");
        // Wire has no timezone. Preserve local wall time; do not invent UTC or a business timezone.
        parsedDate=DateTime.SpecifyKind(parsedDate,DateTimeKind.Unspecified);
        // Guardian uses E/S; retain its exact value and original JSON at ingress.
        // Numeric legacy values remain accepted here; outbound SAP validation is separate.
        var type=Scalar(fields,"TipoPesagem",true)!;
        if(type is not ("E" or "S"))type=Identifier(fields,"TipoPesagem",true)!;
        var id=Identifier(fields,"IdPesagem",true)!;
        var center=Identifier(fields,"Centro",true)!;
        // A VARREDURA DE 09/11/2026, pedida pelo operador depois do terceiro campo da mesma
        // familia derrubar uma pesagem. Todo campo que carrega CODIGO DE CADASTRO DO GUARDIAN
        // passa a aceitar forma de codigo; os que sao numero por natureza continuam digitos, e o
        // motivo de cada um esta escrito aqui - para o proximo nao ter de deduzir:
        //
        //   Material        -> CODIGO do Guardian. O proprio ACM ja suporta material alfanumerico
        //                      ("000ABC", "MAT-TEST.01" nos testes de material dinamico), entao um
        //                      contrato com material assim seria recusado na porta como o
        //                      FU000002 foi.
        //   IdPlanejamento  -> vem do Guardian, sempre vazio ate aqui; mesma familia.
        //   IdParceiro, IdParceiroEntrega, IdTransportadora -> ja abertos (08 e 09/11).
        //
        //   Centro      -> lista fechada (3011/3008) em CentrosAcm. Alfanumerico nao existe.
        //   IdPesagem   -> id da balanca, e vai ao SAP com PadLeft(10,'0') - "0030426". Padding e
        //                  operacao de numero; abrir o campo quebraria o formato do SAP.
        //   ContratoACM -> numero do contrato SAP. A correlacao compara tirando os zeros dos dois
        //                  lados (MesmoIdentificador); e numero dos dois lados por construcao.
        //   TipoPesagem -> "E"/"S" no caminho normal; o desvio numerico e legado.
        var material=CodigoGuardian(fields,"Material")!;
        foreach(var key in new[]{"UsuarioPesagem","UsuarioClassificacao","NomeMotorista","CpfMotorista","Placa","Observacao"})_ = Text(fields,key,false);
        _ = CodigoGuardian(fields,"IdPlanejamento",required:false);
        // IdTransportadora ACEITA CODIGO ALFANUMERICO - autorizado pelo operador em 09/11/2026:
        // "FU000002 e codigo valido do Guardian". Era a TERCEIRA vez da mesma familia: o
        // IdAgendamento ("ACM-6-D") e o IdParceiro ("FU000004") derrubaram pesagem na porta pelo
        // mesmo motivo, porque o cadastro do Guardian usa codigo alfanumerico e a nossa regra
        // exigia digitos.
        //
        // E o campo e LIDO E DESCARTADO: ele nao vai ao SAP, nao e gravado e nao liga nada. A
        // unica coisa que a validacao de digitos fazia aqui era recusar a pesagem 0030425.
        // Continua validado - a forma de codigo, nao texto livre - porque um rotulo digitado no
        // lugar errado nao deve entrar em silencio.
        //
        // O IdPlanejamento ficou como estava, de proposito: ele nao foi autorizado, veio vazio
        // nesta pesagem, e se um dia vier alfanumerico vai cair aqui pelo mesmo caminho - com o
        // nome do campo no log, que e o que torna isso diagnosticavel em um ciclo.
        _ = CodigoGuardian(fields,"IdTransportadora",required:false);
        // IdAgendamento E ROTULO, NAO IDENTIFICADOR - decisao do operador em 08/11/2026: "e uma
        // forma de o pessoal do Guardian se localizar".
        //
        // Ate aqui ele era validado como identificador (^[0-9]+$) e DERRUBAVA a pesagem na porta:
        // "Contrato 5" em 07/11 e "ACM-6-D" em 08/11 levaram 400. Duas pessoas diferentes
        // preencheram com texto porque e assim que o campo e usado - nao era digitacao errada, era
        // a nossa regra errada para esta integracao.
        //
        // Entra como texto e fica gravado como veio. O que vai ao SAP e outra decisao, tomada em
        // ToledoSapODataPayload: la ele vai SEMPRE EM BRANCO.
        _ = Text(fields,"IdAgendamento",false);
        var qualities=Collection(fields,"to_QualidPes",allowEmpty:true).Select(x=>
        {
            var f=Fields(x);
            // Empty strings are meaningful source values, not zeros or missing generated measurements.
            return new ToledoQualidadeCallbackDto(Scalar(f,"Tipo",required:false),Scalar(f,"ValorAferido",required:false));
        }).ToArray();
        var items=Collection(fields,"to_Pesagem",allowEmpty:false).Select(x=>
        {
            var f=Fields(x);
            foreach(var key in new[]{"ParceiroNome","ParceiroCpfCnpj","ParceiroEntregaNome","ObservacaoPesagem","ChaveAcessoNFe"})_=Text(f,key,false);
            _=CodigoGuardian(f,"IdParceiroEntrega",required:false);
            var indice=Index(f,"Indice");var total=Index(f,"NrIndiceTotal");
            var percentage=Weight(f,"PercentualDesdobro");if(percentage>100m)throw Invalid("PercentualDesdobro");
            // IdParceiro ACEITA CODIGO ALFANUMERICO - autorizado pelo operador em 08/11/2026:
            // "FU000004 e codigo valido do Guardian". Ate aqui exigia ^[0-9]+$ e recusava a
            // pesagem na porta.
            //
            // Nao vira texto livre: o campo liga a pesagem ao contrato e segue ao SAP como
            // identificador. Continua exigido, com forma - comeca por letra ou digito, e aceita
            // ponto, hifen e sublinhado. Espaco, acento e controle nao passam.
            return new ToledoItemPesagemCallbackDto(indice,total,Identifier(f,"ContratoACM",true)!,CodigoGuardian(f,"IdParceiro")!,
                percentage,Weight(f,"PesoAntesDesconto"),Weight(f,"PesoAposDesconto")){DocumentoJson=x.GetRawText()};
        }).ToArray();
        // Support either explicit contiguous index convention. Preserve the original convention in JSON.
        if(items.Any(x=>x.NrIndiceTotal!=items.Length) || items.Select(x=>x.Indice).Distinct().Count()!=items.Length)
            throw Invalid("to_Pesagem.indices");
        var indexes=items.Select(x=>x.Indice).Order().ToArray();
        if(!indexes.SequenceEqual(Enumerable.Range(0,items.Length)) && !indexes.SequenceEqual(Enumerable.Range(1,items.Length)))
            throw Invalid("to_Pesagem.indices");
        return new(system,date,parsedDate,type,id,center,material,Weight(fields,"PesoBruto"),Weight(fields,"PesoTara"),
            Weight(fields,"PesoAntesDesconto"),Weight(fields,"PesoAposDesconto"),qualities,items,root.GetRawText());
    }
    private static Dictionary<string,JsonElement> Fields(JsonElement value)
    {
        if(value.ValueKind!=JsonValueKind.Object)throw Invalid("object");
        var fields=new Dictionary<string,JsonElement>(StringComparer.OrdinalIgnoreCase);
        foreach(var field in value.EnumerateObject())if(!fields.TryAdd(field.Name,field.Value))throw Invalid("duplicate_property");
        return fields;
    }
    private static JsonElement[] Collection(Dictionary<string,JsonElement> f,string key,bool allowEmpty)
    {
        if(!f.TryGetValue(key,out var x) || x.ValueKind!=JsonValueKind.Array || x.GetArrayLength()>1000 || (!allowEmpty&&x.GetArrayLength()==0))throw Invalid(key);
        return x.EnumerateArray().ToArray();
    }
    private static string? Text(Dictionary<string,JsonElement> f,string key,bool required)
    {
        if(!f.TryGetValue(key,out var x)||x.ValueKind==JsonValueKind.Null){if(required)throw Invalid(key);return null;}
        if(x.ValueKind!=JsonValueKind.String)throw Invalid(key);
        var s=x.GetString()!;if(s.Length>4096 || s.Any(c=>char.IsControl(c)&&c is not ('\r' or '\n' or '\t')) || (required&&string.IsNullOrWhiteSpace(s)))throw Invalid(key);
        return s;
    }
    private static string? Scalar(Dictionary<string,JsonElement> f,string key,bool required)
    {
        if(f.TryGetValue(key,out var x)&&x.ValueKind==JsonValueKind.Number)
        {var s=x.GetRawText();if(s.Length>128)throw Invalid(key);return s;}
        return Text(f,key,required);
    }
    /// <summary>
    /// Codigo de parceiro do Guardian: alfanumerico, nao so digitos.
    ///
    /// Em 08/11/2026 a pesagem 0030417 trouxe "FU000004" e foi recusada na porta. O operador
    /// confirmou que e codigo valido do Guardian, e a regra de digitos passou a ser a errada.
    ///
    /// SEM VIRAR TEXTO LIVRE: este campo liga a pesagem ao contrato e segue ao SAP como
    /// identificador. Comeca por letra ou digito; aceita ponto, hifen e sublinhado no meio. Espaco
    /// nao passa, nem acento, nem caractere de controle - um "codigo" com espaco e rotulo, e
    /// rotulo ja temos no IdAgendamento.
    /// </summary>
    private static readonly Regex CodigoAlfanumerico=new(@"\A[A-Za-z0-9][A-Za-z0-9._-]*\z",RegexOptions.CultureInvariant);

    private static string? CodigoGuardian(Dictionary<string,JsonElement> f,string key,bool required=true)
    {
        var s=Scalar(f,key,required);
        if(!required&&string.IsNullOrWhiteSpace(s))return s;
        if(s is null||s.Length>128||!CodigoAlfanumerico.IsMatch(s))throw Invalid(key);
        // CODIGO NAO PODE PARECER NUMERO EM OUTRA FORMA.
        //
        // A varredura de 09/11/2026 abriu o Material, e com isso "7e6" passou a casar com a forma
        // de codigo - e havia um teste de 2026 barrando exatamente esse valor, para que o campo
        // nao fosse lido como 7.000.000 em lugar nenhum. A guarda estava certa e eu quase a
        // enfraqueci para a minha mudanca passar.
        //
        // Entao: ou o valor e SO digitos (numero honesto, "7000002"), ou nao pode ser
        // interpretavel como numero. "7e6", "1.5" e "1e3" caem aqui; "FU000002", "000ABC" e
        // "MAT-TEST.01" passam, porque nenhum deles e numero em forma nenhuma.
        if(!s.All(char.IsAsciiDigit)&&
           double.TryParse(s,NumberStyles.Float,CultureInfo.InvariantCulture,out _))throw Invalid(key);
        // Sem padding, sem corte, sem caixa trocada: o valor segue como o Guardian o mandou.
        return s;
    }

    private static string? Identifier(Dictionary<string,JsonElement> f,string key,bool required)
    {
        var s=Scalar(f,key,required);
        if(!required&&(string.IsNullOrEmpty(s)||(key=="IdParceiroEntrega"&&string.IsNullOrWhiteSpace(s))))return s;
        if(s is null || s.Length>128 || !Digits.IsMatch(s))throw Invalid(key);
        // No Int64 or Double conversion, no padding, trimming or zero removal.
        return s;
    }
    private static int Index(Dictionary<string,JsonElement> f,string key)
    {
        var s=Identifier(f,key,true)!;
        if(!int.TryParse(s,NumberStyles.None,CultureInfo.InvariantCulture,out var value)||value<0)throw Invalid(key);
        return value;
    }
    private static decimal Weight(Dictionary<string,JsonElement> f,string key)
    {
        // Normalize only the numeric parsing copy. The persisted Guardian document remains exact.
        var s=Scalar(f,key,true)!.Replace(',','.');
        if(s.Length>128 || !DecimalText.IsMatch(s) || !decimal.TryParse(s,NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var value))throw Invalid(key);
        var dot=s.IndexOf('.');var scale=dot<0?0:s.Length-dot-1;
        var coefficient=BigInteger.Parse(s.Replace(".","",StringComparison.Ordinal),CultureInfo.InvariantCulture);
        var bits=decimal.GetBits(value);var parsed=(BigInteger)(uint)bits[0]+((BigInteger)(uint)bits[1]<<32)+((BigInteger)(uint)bits[2]<<64);
        if(coefficient*BigInteger.Pow(10,(bits[3]>>16)&0x7f)!=parsed*BigInteger.Pow(10,scale))throw Invalid(key);
        return value;
    }
    private static ArgumentException Invalid(string field)=>new("Invalid Toledo field.",field);
}
public sealed record ToledoQualidadeCallbackDto(string? Tipo,string? ValorAferido);
public sealed record ToledoItemPesagemCallbackDto(int Indice,int NrIndiceTotal,string ContratoACM,string IdParceiro,
    decimal PercentualDesdobro,decimal PesoAntesDesconto,decimal PesoAposDesconto)
{ public string DocumentoJson {get;init;}=""; }
