// Licensed under GPL-3.0. See LICENSE.
//
//  AlborButtonWords.swift
//  Albor
//
//  What buttons are called in other languages, so a click that sends, pays or deletes is known outside English too
//  (owner, 23 Dec 2026). In a language that isn't here Albor can't tell, and asks (AlborClickApproval).
//  A word too many costs one question; a word missing could cost a message sent. Foundation only, for its checks.
//

import Foundation

enum AlborButtonWords {
    private struct Words {
        /// Sends, posts, confirms, signs in, accepts, uploads or shares.
        let commit: String
        let pay: String
        let delete: String
    }

    /// Words are kept apart by commas; a phrase counts as a whole.
    private static let languages: [String: Words] = [
        "nl": Words(commit: "verzenden,verzend,versturen,verstuur,stuur,sturen,plaatsen,plaats,publiceren,publiceer,beantwoorden,reageren,indienen,bevestigen,bevestig,inloggen,log in,aanmelden,meld aan,registreren,account aanmaken,accepteren,akkoord,uploaden,delen,deel,doorsturen,reserveren,reserveer,boeken,boek,toepassen,uitnodigen,afronden,voltooien,opzeggen",
                    pay: "betalen,betaal,nu betalen,veilig betalen,kopen,koop,nu kopen,bestellen,bestel,bestelling plaatsen,bestelling afronden,plaats bestelling,afrekenen,doneren,doneer,geld overmaken,overmaken,abonneren",
                    delete: "verwijderen,verwijder,wissen,wis,prullenbak,weggooien,account sluiten"),
        "de": Words(commit: "senden,absenden,abschicken,schicken,veröffentlichen,posten,antworten,einreichen,bestätigen,anmelden,einloggen,registrieren,konto erstellen,akzeptieren,zustimmen,hochladen,teilen,weiterleiten,reservieren,buchen,einladen,abschließen,kündigen",
                    pay: "bezahlen,zahlen,jetzt bezahlen,jetzt kaufen,kaufen,bestellen,jetzt bestellen,zahlungspflichtig bestellen,bestellung abschließen,zur kasse,überweisen,spenden,abonnieren",
                    delete: "löschen,endgültig löschen,entfernen,verwerfen,papierkorb,zurücksetzen,konto schließen"),
        "fr": Words(commit: "envoyer,publier,répondre,soumettre,valider,confirmer,se connecter,connexion,s'inscrire,inscription,créer un compte,accepter,j'accepte,téléverser,téléverser un fichier,partager,transférer,réserver,inviter,appliquer,terminer,résilier",
                    pay: "payer,acheter,commander,passer la commande,passer commande,valider la commande,valider ma commande,confirmer le paiement,confirmer la commande,régler,faire un don,s'abonner,virement",
                    delete: "supprimer,effacer,retirer,corbeille,réinitialiser,fermer le compte"),
        "es": Words(commit: "enviar,publicar,responder,confirmar,iniciar sesión,entrar,acceder,registrarse,crear cuenta,aceptar,subir,compartir,reenviar,reservar,invitar,aplicar,finalizar,completar,cancelar suscripción",
                    pay: "pagar,pagar ahora,comprar,comprar ahora,realizar pedido,hacer pedido,finalizar compra,finalizar pedido,confirmar pago,confirmar pedido,confirmar compra,donar,transferir,suscribirse,tramitar pedido",
                    delete: "eliminar,borrar,quitar,suprimir,descartar,papelera,restablecer,cerrar cuenta"),
        "pt": Words(commit: "enviar,publicar,postar,responder,submeter,confirmar,entrar,iniciar sessão,fazer login,cadastrar,registar,registrar,criar conta,aceitar,carregar,compartilhar,partilhar,encaminhar,reservar,convidar,aplicar,concluir",
                    pay: "pagar,pagar agora,comprar,comprar agora,finalizar compra,finalizar pedido,fazer pedido,confirmar pagamento,confirmar pedido,confirmar compra,doar,transferir,assinar,subscrever",
                    delete: "excluir,eliminar,apagar,remover,descartar,lixeira,redefinir,encerrar conta"),
        "it": Words(commit: "invia,inviare,pubblica,pubblicare,rispondi,conferma,confermare,accedi,registrati,crea account,accetta,accetto,carica,condividi,inoltra,prenota,invita,applica,completa,disdici",
                    pay: "paga,pagare,paga ora,acquista,acquista ora,compra,compra ora,ordina,effettua ordine,concludi ordine,completa ordine,conferma pagamento,conferma ordine,conferma acquisto,vai alla cassa,dona,bonifico,trasferisci,abbonati",
                    delete: "elimina,eliminare,cancella,cancellare,rimuovi,svuota,cestino,scarta,ripristina,chiudi account"),
        "ca": Words(commit: "envia,enviar,publica,respon,confirma,confirmar,inicia sessió,registra't,accepta,puja,comparteix,reserva",
                    pay: "paga,pagar,compra,comprar,fes la comanda,finalitza la compra,dona", delete: "suprimeix,elimina,esborra"),
        "da": Words(commit: "send,indsend,udgiv,offentliggør,svar,bekræft,log ind,log på,tilmeld,opret konto,accepter,upload,videresend,reserver,book,inviter,anvend,fuldfør,opsig",
                    pay: "betal,betal nu,køb,køb nu,bestil,afgiv ordre,gennemfør køb,gå til kassen,doner,overfør,abonner", delete: "slet,fjern,kassér,papirkurv,nulstil"),
        "sv": Words(commit: "skicka,skicka in,publicera,svara,bekräfta,logga in,registrera,registrera dig,skapa konto,acceptera,godkänn,ladda upp,dela,vidarebefordra,reservera,boka,bjud in,slutför,säg upp",
                    pay: "betala,betala nu,köp,köp nu,beställ,lägg beställning,slutför köp,till kassan,donera,skänk,överför,prenumerera", delete: "radera,ta bort,släng,papperskorg,återställ"),
        "nb": Words(commit: "send,send inn,publiser,svar,bekreft,logg inn,registrer,registrer deg,opprett konto,godta,aksepter,last opp,videresend,reserver,bestill time,inviter,fullfør,si opp",
                    pay: "betal,betal nå,kjøp,kjøp nå,bestill,fullfør kjøp,til kassen,doner,overfør,abonner", delete: "slett,fjern,forkast,papirkurv,tilbakestill"),
        "fi": Words(commit: "lähetä,julkaise,vastaa,vahvista,kirjaudu,kirjaudu sisään,rekisteröidy,luo tili,hyväksy,lataa palvelimelle,jaa,välitä,varaa,kutsu,irtisano",
                    pay: "maksa,maksa nyt,osta,osta nyt,tilaa,vahvista tilaus,siirry kassalle,kassalle,lahjoita,siirrä rahaa", delete: "poista,tyhjennä,hylkää,roskakori,nollaa"),
        "is": Words(commit: "senda,birta,svara,staðfesta,skrá inn,innskrá,nýskrá,samþykkja,hlaða upp,deila,bóka", pay: "borga,greiða,kaupa,panta,ganga frá kaupum", delete: "eyða,fjarlægja,henda"),
        "pl": Words(commit: "wyślij,opublikuj,publikuj,odpowiedz,potwierdź,zatwierdź,zaloguj,zaloguj się,zarejestruj,zarejestruj się,załóż konto,akceptuj,akceptuję,zgadzam się,prześlij,udostępnij,przekaż,zarezerwuj,zaproś,zastosuj,zakończ",
                    pay: "zapłać,płacę,zapłać teraz,kup,kup teraz,kupuję i płacę,zamów,zamawiam,złóż zamówienie,zamówienie z obowiązkiem zapłaty,przelej,wpłać,subskrybuj", delete: "usuń,skasuj,wyczyść,odrzuć,kosz,opróżnij,zresetuj"),
        "cs": Words(commit: "odeslat,poslat,zveřejnit,publikovat,odpovědět,potvrdit,přihlásit,přihlásit se,registrovat,vytvořit účet,přijmout,souhlasím,nahrát,sdílet,přeposlat,rezervovat,pozvat,použít,dokončit",
                    pay: "zaplatit,koupit,koupit nyní,objednat,odeslat objednávku,dokončit objednávku,k pokladně,přispět,darovat,předplatit", delete: "smazat,odstranit,vymazat,zahodit,koš,obnovit výchozí"),
        "sk": Words(commit: "odoslať,poslať,zverejniť,publikovať,odpovedať,potvrdiť,prihlásiť,prihlásiť sa,registrovať,vytvoriť účet,prijať,súhlasím,nahrať,zdieľať,preposlať,rezervovať,pozvať,dokončiť",
                    pay: "zaplatiť,kúpiť,kúpiť teraz,objednať,odoslať objednávku,dokončiť objednávku,k pokladni,darovať,predplatiť", delete: "zmazať,odstrániť,vymazať,zahodiť,kôš"),
        "hu": Words(commit: "küldés,elküldés,elküld,közzététel,válasz,megerősítés,megerősít,jóváhagyás,bejelentkezés,belépés,regisztráció,fiók létrehozása,elfogadás,elfogadom,feltöltés,megosztás,továbbítás,foglalás,meghívás,befejezés",
                    pay: "fizetés,fizetek,vásárlás,megveszem,vásárlás most,megrendelés,megrendelem,rendelés,rendelés leadása,pénztár,adományozás,átutalás,előfizetés", delete: "törlés,törlöm,eltávolítás,elvetés,kuka,visszaállítás"),
        "ro": Words(commit: "trimite,publică,postează,răspunde,confirmă,conectare,autentificare,intră în cont,înregistrare,creează cont,acceptă,accept,încarcă,distribuie,redirecționează,rezervă,invită,aplică,finalizează",
                    pay: "plătește,plătește acum,cumpără,cumpără acum,comandă,plasează comanda,trimite comanda,finalizează comanda,donează,transferă,abonează-te", delete: "șterge,elimină,înlătură,golește,coș de gunoi,resetează"),
        "bg": Words(commit: "изпрати,изпращане,публикувай,отговори,потвърди,потвърждавам,вход,влез,регистрация,регистрирай се,създай акаунт,приеми,приемам,съгласен съм,качи,сподели,препрати,резервирай,покани,завърши",
                    pay: "плати,плащане,плати сега,купи,купи сега,поръчай,поръчвам,направи поръчка,завърши поръчката,дари,преведи,абонирай се", delete: "изтрий,изтриване,премахни,изчисти,откажи се от,кошче"),
        "hr": Words(commit: "pošalji,pošaljite,slanje,objavi,odgovori,potvrdi,potvrdite,prijava,prijavi se,prijavite se,registracija,registriraj se,registruj se,otvori račun,prihvati,prihvaćam,prihvatam,učitaj,podijeli,podeli,proslijedi,prosledi,rezerviraj,rezerviši,pozovi,završi",
                    pay: "plati,plaćanje,plati odmah,kupi,kupi sada,kupi odmah,naruči,naručite,pošalji narudžbu,završi kupnju,završi kupovinu,na blagajnu,doniraj,uplati,pretplati se", delete: "izbriši,obriši,ukloni,odbaci,isprazni,smeće,kanta"),
        "sr": Words(commit: "пошаљи,објави,одговори,потврди,пријава,пријави се,региструј се,прихвати,отпреми,подели,проследи,резервиши,позови,заврши",
                    pay: "плати,купи,купи одмах,наручи,поручи,заврши куповину,донирај,претплати се", delete: "избриши,обриши,уклони,одбаци,испразни"),
        "sl": Words(commit: "pošlji,oddaj,objavi,odgovori,potrdi,prijava,prijavi se,registracija,registriraj se,ustvari račun,sprejmi,sprejmem,naloži,deli,posreduj,rezerviraj,povabi,zaključi",
                    pay: "plačaj,plačilo,kupi,kupi zdaj,naroči,oddaj naročilo,zaključi nakup,na blagajno,doniraj,nakaži,naroči se", delete: "izbriši,odstrani,počisti,zavrzi,koš"),
        "el": Words(commit: "αποστολή,στείλε,στείλτε,δημοσίευση,απάντηση,υποβολή,επιβεβαίωση,σύνδεση,είσοδος,εγγραφή,δημιουργία λογαριασμού,αποδοχή,αποδέχομαι,συμφωνώ,μεταφόρτωση,κοινοποίηση,προώθηση,κράτηση,πρόσκληση,ολοκλήρωση",
                    pay: "πληρωμή,πληρώστε,πληρωμή τώρα,αγορά,αγοράστε,αγορά τώρα,παραγγελία,ολοκλήρωση παραγγελίας,ολοκλήρωση αγοράς,ταμείο,δωρεά,μεταφορά χρημάτων,συνδρομή", delete: "διαγραφή,κατάργηση,αφαίρεση,εκκαθάριση,απόρριψη,κάδος,επαναφορά"),
        "tr": Words(commit: "gönder,yayınla,paylaş,yanıtla,cevapla,onayla,giriş yap,oturum aç,kayıt ol,üye ol,hesap oluştur,kabul et,kabul ediyorum,yükle,ilet,rezervasyon yap,rezerve et,davet et,uygula,tamamla",
                    pay: "öde,ödeme yap,ödemeyi tamamla,şimdi öde,satın al,hemen al,sipariş ver,siparişi onayla,siparişi tamamla,alışverişi tamamla,bağış yap,para gönder,havale,abone ol", delete: "sil,kaldır,temizle,boşalt,çöp kutusu,sıfırla,hesabı kapat"),
        "ru": Words(commit: "отправить,послать,опубликовать,разместить,ответить,подтвердить,подтверждаю,войти,вход,зарегистрироваться,регистрация,создать аккаунт,принять,принимаю,согласен,согласиться,загрузить,поделиться,переслать,забронировать,записаться,пригласить,применить,завершить",
                    pay: "оплатить,заплатить,оплата,купить,купить сейчас,заказать,оформить заказ,подтвердить заказ,сделать заказ,пожертвовать,перевести деньги,перевести,подписаться", delete: "удалить,удалить навсегда,убрать,стереть,очистить,корзина,сбросить,закрыть аккаунт"),
        "uk": Words(commit: "надіслати,відправити,опублікувати,відповісти,підтвердити,підтверджую,увійти,вхід,зареєструватися,реєстрація,створити обліковий запис,прийняти,приймаю,погоджуюсь,завантажити,поділитися,переслати,забронювати,записатися,запросити,застосувати,завершити",
                    pay: "оплатити,сплатити,заплатити,купити,купити зараз,замовити,оформити замовлення,підтвердити замовлення,пожертвувати,переказати,підписатися", delete: "видалити,вилучити,прибрати,стерти,очистити,кошик,скинути"),
        "lt": Words(commit: "siųsti,išsiųsti,skelbti,paskelbti,atsakyti,patvirtinti,prisijungti,registruotis,sukurti paskyrą,priimti,sutinku,įkelti,dalintis,bendrinti,persiųsti,rezervuoti,pakviesti,baigti", pay: "mokėti,apmokėti,pirkti,pirkti dabar,užsakyti,pateikti užsakymą,aukoti,pervesti,prenumeruoti", delete: "ištrinti,trinti,pašalinti,šalinti,išvalyti,šiukšliadėžė"),
        "lv": Words(commit: "sūtīt,nosūtīt,publicēt,atbildēt,apstiprināt,pieslēgties,ieiet,reģistrēties,izveidot kontu,pieņemt,piekrītu,augšupielādēt,kopīgot,dalīties,pārsūtīt,rezervēt,uzaicināt,pabeigt", pay: "maksāt,apmaksāt,pirkt,pirkt tagad,pasūtīt,veikt pasūtījumu,ziedot,pārskaitīt,abonēt", delete: "dzēst,izdzēst,noņemt,notīrīt,atkritne"),
        "et": Words(commit: "saada,avalda,postita,vasta,kinnita,logi sisse,registreeru,loo konto,nõustu,nõustun,laadi üles,jaga,edasta,broneeri,kutsu,lõpeta", pay: "maksa,maksa kohe,osta,osta kohe,telli,esita tellimus,vormista tellimus,anneta,kanna üle", delete: "kustuta,eemalda,tühjenda,prügikast"),
        "ar": Words(commit: "إرسال,ارسال,أرسل,نشر,انشر,رد,تأكيد,تسجيل الدخول,دخول,تسجيل,إنشاء حساب,قبول,أوافق,موافق,رفع,تحميل ملف,مشاركة,إعادة توجيه,حجز,احجز,احجز الآن,دعوة,تقديم,إتمام",
                    pay: "دفع,ادفع,ادفع الآن,الدفع,شراء,اشتر,اشتر الآن,اشتري الآن,اطلب,اطلب الآن,إتمام الطلب,تأكيد الطلب,إتمام الشراء,تبرع,تحويل,اشترك", delete: "حذف,احذف,إزالة,مسح,إفراغ,سلة المهملات,إعادة تعيين"),
        "he": Words(commit: "שלח,שליחה,שלחו,פרסם,פרסום,השב,אישור,אשר,התחבר,התחברות,כניסה,הרשמה,הירשם,צור חשבון,קבל,אני מסכים,מסכים,העלה,העלאה,שתף,שיתוף,העבר,הזמן מקום,הזמנת מקום,הזמן,סיום",
                    pay: "שלם,תשלום,לתשלום,שלם עכשיו,קנה,קנה עכשיו,קנייה,רכישה,בצע הזמנה,ביצוע הזמנה,לקופה,תרום,תרומה,העברת כסף,הירשם כמנוי", delete: "מחק,מחיקה,הסר,הסרה,נקה,רוקן,אשפה,איפוס"),
        "fa": Words(commit: "ارسال,بفرست,انتشار,پاسخ,تأیید,تایید,ورود,ثبت نام,ثبت‌نام,ثبت,ایجاد حساب,پذیرش,موافقم,قبول,بارگذاری,آپلود,اشتراک‌گذاری,رزرو,دعوت", pay: "پرداخت,خرید,خرید کنید,ثبت سفارش,سفارش,تکمیل خرید,اهدا,انتقال وجه,اشتراک", delete: "حذف,پاک کردن,برداشتن,سطل زباله,بازنشانی"),
        "hi": Words(commit: "भेजें,भेजे,पोस्ट करें,प्रकाशित करें,जवाब दें,पुष्टि करें,जमा करें,सबमिट करें,लॉग इन करें,लॉग इन,साइन इन करें,साइन अप करें,पंजीकरण करें,खाता बनाएं,स्वीकार करें,सहमत,अपलोड करें,शेयर करें,साझा करें,बुक करें,आमंत्रित करें", pay: "भुगतान करें,भुगतान,अभी भुगतान करें,खरीदें,अभी खरीदें,ऑर्डर करें,ऑर्डर दें,दान करें,सदस्यता लें", delete: "हटाएं,हटाएँ,मिटाएं,डिलीट करें,निकालें,साफ़ करें,रीसेट करें"),
        "id": Words(commit: "kirim,kirimkan,hantar,terbitkan,posting,siarkan,balas,konfirmasi,sahkan,masuk,log masuk,daftar,buat akun,cipta akaun,terima,setuju,saya setuju,unggah,muat naik,bagikan,kongsi,teruskan,pesan tempat,tempah,undang,terapkan,selesaikan",
                    pay: "bayar,bayar sekarang,beli,beli sekarang,pesan,pesan sekarang,buat pesanan,checkout,donasi,derma,transfer,langganan,berlangganan", delete: "hapus,padam,buang,singkirkan,kosongkan,tong sampah,setel ulang"),
        "vi": Words(commit: "gửi,đăng,đăng bài,trả lời,xác nhận,đăng nhập,đăng ký,tạo tài khoản,chấp nhận,đồng ý,tải lên,chia sẻ,chuyển tiếp,đặt chỗ,đặt lịch,mời,áp dụng,hoàn tất", pay: "thanh toán,thanh toán ngay,mua,mua ngay,đặt hàng,đặt mua,quyên góp,chuyển tiền,đăng ký gói", delete: "xóa,xoá,gỡ,gỡ bỏ,loại bỏ,thùng rác,đặt lại"),
        "th": Words(commit: "ส่ง,โพสต์,เผยแพร่,ตอบกลับ,ยืนยัน,เข้าสู่ระบบ,ลงทะเบียน,สมัคร,สร้างบัญชี,ยอมรับ,ตกลง,อัปโหลด,แชร์,แบ่งปัน,จอง,เชิญ,เสร็จสิ้น", pay: "ชำระเงิน,จ่ายเงิน,จ่าย,ซื้อ,ซื้อเลย,สั่งซื้อ,บริจาค,โอนเงิน,สมัครสมาชิก", delete: "ลบ,เอาออก,นำออก,ล้าง,ถังขยะ,รีเซ็ต"),
        "ja": Words(commit: "送信,送る,投稿,公開,返信,確認,確定,提出,ログイン,サインイン,登録,アカウントを作成,同意,承諾,承認,アップロード,共有,シェア,転送,予約,招待,適用,申し込,申込,完了,解約,退会", pay: "支払,お支払い,購入,今すぐ買う,買う,注文,レジに進む,決済,寄付,振込,送金,課金,定期購読", delete: "削除,消去,取り除,破棄,ゴミ箱,リセット"),
        "ko": Words(commit: "보내기,전송,발송,게시,올리기,답장,답글,확인,제출,로그인,가입,회원가입,계정 만들기,동의,수락,승인,업로드,공유,전달,예약,초대,적용,신청,완료,해지,탈퇴,등록", pay: "결제,지불,구매,바로구매,구입,주문,후원,기부,송금,이체,구독", delete: "삭제,제거,지우기,비우기,휴지통,초기화"),
        "zh": Words(commit: "发送,發送,傳送,寄出,发布,發布,發佈,发表,發表,回复,回覆,确认,確認,提交,送出,登录,登入,登錄,注册,註冊,创建账户,建立帳戶,同意,接受,上传,上傳,分享,转发,轉寄,預約,预约,预订,預訂,邀请,邀請,应用,申请,申請,完成,确定,確定", pay: "支付,付款,付费,付費,立即购买,立即購買,购买,購買,买,買,下单,下單,订购,訂購,提交订单,提交訂單,结算,結帳,结账,捐款,捐赠,捐贈,转账,轉帳,订阅,訂閱,充值", delete: "删除,刪除,移除,清除,清空,丢弃,捨棄,垃圾桶,回收站,重置,注销"),
    ]
    /// The same words under the other codes pages use.
    private static let sameAs = ["no": "nb", "nn": "nb", "ms": "id", "bs": "hr", "iw": "he", "in": "id", "gl": "pt", "yue": "zh"]
    /// Written without spaces: looked for anywhere in the name.
    private static let unspaced: Set<String> = ["ja", "zh", "th", "ko"]

    private struct Found { var commit: [String] = [], pay: [String] = [], delete: [String] = [] }
    private static let spaced = gather { !unspaced.contains($0) }
    private static let joined = gather { unspaced.contains($0) }

    private static func gather(_ wanted: (String) -> Bool) -> Found {
        var all = Found()
        for (code, words) in languages where wanted(code) {
            all.commit += list(words.commit); all.pay += list(words.pay); all.delete += list(words.delete)
        }
        return all
    }
    private static func list(_ words: String) -> [String] { words.split(separator: ",").map { plain(String($0)) } }

    /// Lower case, without accents, words one space apart: "S'INSCRIRE" is "s inscrire", "Verstuur!" is "verstuur".
    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
            .replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "ł", with: "l")
            .split { c in !(c.isLetter || c.isNumber || c.unicodeScalars.contains { $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark }) }
            .joined(separator: " ")
    }

    static func commits(_ button: String) -> Bool { has(button, spaced.commit, joined.commit) }
    static func deletes(_ button: String) -> Bool { has(button, spaced.delete, joined.delete) }
    static func aboutMoney(_ button: String) -> Bool { has(button, spaced.pay, joined.pay) }
    /// Pressing it pays: the name begins with the word ("Betaal €12"), so "Mijn bestellen" isn't one.
    static func pays(_ button: String) -> Bool {
        let name = plain(button) + " "
        return spaced.pay.contains { name.hasPrefix($0 + " ") } || joined.pay.contains { name.contains($0) }
    }

    private static func has(_ button: String, _ words: [String], _ anywhere: [String]) -> Bool {
        let name = " " + plain(button) + " "
        if name == " del " || name == " at " { return true }   // Danish "share", Turkish "discard"; inside a sentence they are other words
        return words.contains { name.contains(" " + $0 + " ") } || anywhere.contains { name.contains($0) }
    }

    // MARK: - What Albor can read

    /// Whether the words above cover a language ("nl-BE", "zh-Hant", "en").
    static func reads(_ code: String) -> Bool {
        let first = code.lowercased().split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? ""
        return first == "en" || languages[sameAs[first] ?? first] != nil
    }

    static func sameLanguage(_ one: String, _ other: String) -> Bool {
        func base(_ code: String) -> String {
            let first = code.lowercased().split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? ""
            return sameAs[first] ?? first
        }
        return !one.isEmpty && base(one) == base(other)
    }

    /// Whether English from a translator sends, pays or deletes. A translator words things its own way ("Absenden"
    /// becomes "dispatch", "spedizione" becomes "sending"), so it goes by the start of each word.
    static func soundsRisky(_ english: String) -> Bool {
        english.range(of: #"\b(send|sent|submit|submission|dispatch|mail|post(?!al|er|code)|publish|publication|broadcast|repl(y|ies)|respon[ds]|answer|forward|confirm|approv|accept|agree|consent|allow|authori[sz]|sign|log ?in|log ?on|enter|entry|regist|enrol|join|upload|shar(e|ing)|invit|appl(y|ied|ication)|book|reserv|place|finish|complet|finali[sz]|conclu|pay|paid|buy|purchas|order|check ?out|donat|subscri|unsubscri|transfer|withdraw|ship|delet|remov|eras|discard|trash|wip|clear|empty|reset|cancel|terminat|deactivat|clos(e|ing) (the |your |my )?account)\w*"#,
                      options: [.regularExpression, .caseInsensitive]) != nil
            || ["continue", "next", "proceed", "next step", "save", "done", "ok", "okay", "yes"].contains(plain(english))
    }

    static func isEnglish(_ code: String) -> Bool { code.lowercased().hasPrefix("en") }

    /// Letters of an alphabet none of the languages above use ("გაგზავნა", "পাঠান").
    static func hasUnreadLetters(_ text: String) -> Bool {
        let known = #"[\p{Latin}\p{Greek}\p{Cyrillic}\p{Arabic}\p{Hebrew}\p{Devanagari}\p{Thai}\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Common}\p{Inherited}]"#
        return text.replacingOccurrences(of: known, with: "", options: .regularExpression).contains { $0.isLetter }
    }
}
