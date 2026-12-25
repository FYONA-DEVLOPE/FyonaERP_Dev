"""What Sara says to a marketer at 8:00 and 14:00 (owner 25-12b).

Every reminder is built for the one it goes to: his own figures, his areas,
how long he has worked, what he sells, the day of the week, the season and
the Muslim occasions. A message is a line about his situation and an idea he
can use today — shops, but also friends, family, old customers, groups and
his team. The two are chosen apart, so the pools below give thousands of
different messages, and one he already read is not sent again for weeks.

Where the model answers in time it writes the afternoon's message from the
same facts; what it writes is checked and, at any doubt, the written one
goes. It is never told the marketer's name, code or number.
"""
from __future__ import annotations

import json
import re
from datetime import date
from typing import Optional

from app.core.logging import get_logger
from app.domain.services import hijri

logger = get_logger("partners_rush")

TITLES = {
    8: ("صباح الرزق يا {name}", "يلا يا {name} نبدأ", "صباح الهمة يا {name}", "يومك طيب يا {name}", "صباح الخير يا بطل", "فكرة لصباحك يا {name}",
        "أول اليوم رزق", "سارة معك يا {name}", "جاهز يا {name}؟", "صباح جديد وفرصة جديدة", "خطوة اليوم يا {name}", "نبدأها صح"),
    14: ("الجولة الثانية يا {name}", "كيف يومك يا {name}؟", "باقي في اليوم رزق", "العصر وقتك يا {name}", "فكرة سريعة يا {name}", "كمّل يا بطل",
         "وقفة مع سارة", "يا {name} اسمع هذي", "نص اليوم الثاني", "لا يفوتك اليوم يا {name}", "سارة تذكّرك", "قبل ما يخلص اليوم"),
}

# ── his situation ── ({n}, {area}, {rate}, {level}, {balance} from his own figures)
SITUATION = {
    "leads_new": ("معك {n} طلب جديد ينتظرك في «طلبات التفعيل»، ابدأ به قبل أي شي.",
                  "{n} طلب جديد وصلك من الإدارة. التاجر جاهز، بس يشتي منك اتصال.",
                  "افتح «طلبات التفعيل»، ينتظرك فيها {n} طلب، واللي يرد بسرعة يكسب التاجر."),
    "leads_running": ("عندك {n} طلب قيد التنفيذ. زور التاجر وخلّص، وبعدها اضغط «تم التنفيذ».",
                      "باقي عليك تفعّل {n} طلب. اتصل دحين وحدّد موعد.",
                      "لا تترك الطلب معلّق: {n} قيد التنفيذ. نص ساعة عند التاجر تقفله."),
    "pending": ("لك {n} عملية قيد المراجعة. ما عليك شي فيها، كمّل مع غيرها.",
                "{n} عملية تنتظر الإدارة. وأنت تنتظر جهّز اللي بعدها.",
                "عمولة {n} عملية في الطريق إن شاء الله، زد عليها وحدة اليوم."),
    "first": ("أول عملية هي الأصعب، وبعدها كل شي أسهل.", "كلنا بدينا من الصفر. اليوم ممكن يكون يوم أول تاجر لك.",
              "لسه ما سجلت أول عملية، وهذا عادي. جرّب الكلام على شخص تعرفه أول.", "ابدأ بأسهل باب: واحد يثق فيك.",
              "لا تحسب كم بتكسب من أول يوم، فكّر بس في أول تاجر.", "أول تاجر يعلّمك أكثر من عشرين شرح."),
    "newbie": ("أنت جديد معنا وكل يوم تتعلم شي. احفظ جملة وحدة تعرّف فيها النظام.", "في أول أيامك الأهم تتعود تحكي عن النظام بثقة.",
               "افتح النظام في جوالك وسجّل فاتورة وهمية، اللي يعرفه يبيعه.", "لا تستعجل، خلّ هدفك هالأسبوع خمس محادثات بس."),
    "quiet": ("لك {n} يوم بدون عملية. ارجع بخطوة صغيرة اليوم.", "مرّت {n} أيام هادية. تاجر واحد يرجّع الحماس.",
              "{n} يوم من آخر عملية، وقتها نغيّر الطريقة: جرّب ناس ما كلمتهم قبل.", "الأيام الهادية تجي للكل. من {n} يوم ما سجلت، واليوم يوم مناسب.",
              "آخر عملية لك من {n} يوم. شوف مين قال لك «بعدين» وارجع له."),
    "hot": ("سجّلت {n} عمليات في سبعة أيام، ماشي صح!", "أسبوعك قوي: {n} عمليات. حافظ على نفس الوقت ونفس الطريقة.",
            "{n} عمليات هالأسبوع، والناس بدأت تعرفك.", "أنت في أحسن أيامك، {n} عمليات في أسبوع. لا توقف."),
    "rejected": ("عندك عمليات مرفوضة. خلّك جنب التاجر وقت الدفع وتأكد إن صورة السند واضحة.",
                 "أكثر الرفض من صورة سند مو واضحة. خذها في ضوء زين قبل الإرسال.",
                 "افتح العملية المرفوضة واقرأ السبب، يمكن حلها دقيقتين."),
    "payout": ("رصيدك وصل حد الصرف. من «الرئيسية» اضغط «طلب الصرف».", "تعبك صار جاهز للاستلام: «طلب الصرف» مفتوح لك.",
               "تقدر تطلب صرف أرباحك دحين، والباقي نكمّل عليه."),
    "desktop": ("نسبتك في نسخة الكمبيوتر {rate}%، أعلى من الجوال، وما بعت منها للحين.", "المحل اللي عنده كاشير يناسبه الكمبيوتر، ونصيبك فيه {rate}%.",
                "جرّب اليوم تكلم محل كبير عن نسخة الكمبيوتر، {rate}% لك من الاشتراك."),
    "team": ("باقي لك {n} أعضاء وترتفع نسبتك لمستوى {level}.", "لو تضيف {n} للفريق توصل مستوى {level}.",
             "{n} مسوقين بس بينك وبين مستوى {level}. مين من أصحابك يدور دخل؟"),
    "team_small": ("تعرف شخص شاطر في الكلام؟ خلّه ينضم لفريقك.", "الشغل مع فريق أخف وأكثر. ابدأ بعضو واحد.",
                   "اللي يشتغل في فريقك يزيد دخلك وهو يزيد دخله."),
    "no_area": ("حدّد «مناطق التسويق» من «الحساب»، وتوصلك طلبات التجار القريبين.", "للحين ما اخترت مناطقك، وهذا يضيّع عليك طلبات جاهزة."),
    "area": ("«{area}» من مناطقك. متى آخر مرة مشيت فيها؟", "اليوم خلّه لـ«{area}»، شارع واحد بس ومن أوله لآخره.", "في «{area}» محلات يمكن ما زارها أحد للحين. كن أول واحد.",
             "ناس «{area}» يعرفون بعض. تاجر واحد راضي يجيب لك اللي جنبه.", "لو معك مشوار في «{area}» اليوم، خذ معك كودك.",
             "اكتب أسماء خمسة محلات تعرفها في «{area}» وابدأ بأقربها لقلبك.", "«{area}» بعد صلاة العصر تختلف عن الصبح. جرّب وقت جديد.", "مين تعرف ساكن أو يشتغل في «{area}»؟ خلّه يعرّفك."),
    "region": ("محافظة {area} كبيرة، وكل حارة فيها فرصة.", "شغلك في {area}؟ ابدأ من الناس اللي يعرفوك هناك.", "أهل {area} يحبون اللي يجيهم بكلام واضح وبدون لف."),
    "morning_man": ("أكثر عملياتك تجي الصبح، يعني دحين وقتك.", "لاحظت إنك تنجح في الصباح. خلّ أهم موعد لك بدري."),
    "evening_man": ("أكثر عملياتك تجي بعد الظهر. خلّ الصبح للترتيب والعصر للقاء.", "طبعك مسائي في الشغل، جهّز موعد العصر من دحين."),
    "veteran": ("لك {n} يوم معنا، وخبرتك صارت رأس مالك.", "بعد {n} يوم أنت تعرف التاجر من أول كلمة.", "{n} يوم من التعب الحلو. عملاءك القدامى أحسن دعاية لك."),
    "phone_seller": ("أنت شاطر في اشتراكات الجوال. اسأل كل واحد منهم: عندك محل ثاني؟", "عملاء الجوال اللي عندك، شوف مين كبر شغله وصار يناسبه الكمبيوتر."),
    "steady": ("شغلك ماشي بهدوء، وزيادة صغيرة كل يوم تفرق.", "كل محادثة اليوم بذرة، وبعضها يطلع بعد شهر.", "ما في يوم ضايع، حتى اللي قال «لا» صار يعرفك.",
               "الرزق على الله، وعليك الخطوة.", "خمس دقايق ترتيب قبل الشغل توفر ساعة لف.", "قسّم يومك: ناس جدد، وناس وعدوك.", "الصادق يكسب مرتين: عمولة وسمعة.",
               "لا تقارن نفسك بأحد، قارن أسبوعك باللي قبله."),
}

# ── the idea of the day ──
IDEAS = {
    "friends": (
        "افتح جهات الاتصال في جوالك وعلّم على خمسة عندهم شغل خاص.", "أرسل لصديق عنده محل: «عندي شي بيريحك من الدفتر، متى أمر عليك؟»",
        "ابن عمك أو جارك اللي يبيع من البيت؟ النظام يناسبه من الجوال.", "اسأل أهلك: مين من معارفنا فتح محل جديد؟",
        "كلّم زميل دراسة قديم، كثير منهم صار عنده مشروع.", "في أول جلسة مع أصحابك اسألهم كيف يحسبون ديونهم.",
        "الحلاق والبقال اللي تتعامل معهم كل يوم يعرفونك، ابدأ بهم.", "اطلب من صديق يعرّفك على تاجر واحد بس.",
        "حالة الواتساب مجانية: صورة من النظام وجملة وحدة عن فائدته.", "قل لأصحابك إيش تشتغل بالضبط، نصهم ما يعرف.",
        "اللي يبيع في إنستغرام أو واتساب من معارفك محتاج يعرف ربحه.", "زوّد الخير: ساعد قريبك يرتب ديونه في النظام وبيتكلم عنك.",
        "صاحب البيت اللي عنده مصاريف وديون يناسبه القسم الشخصي.", "اسأل في مجموعة العائلة: مين يعرف أحد عنده مخزن أو توزيع؟",
        "الناس تشتري من اللي تثق فيه، وأول ناس يثقون فيك أهلك وأصحابك."),
    "shops": (
        "ادخل كزبون أول، اشترِ شي بسيط، وبعدها افتح الكلام.", "اسأل التاجر: «كم لك ديون عند الناس؟» وخلّه يحكي.",
        "وريه الفاتورة وهي تطلع من الجوال، شوفته أقوى من مية كلمة.", "محل واحد تعطيه وقته أحسن من عشرة تمر عليهم.",
        "اختر نوع واحد اليوم: صيدليات بس، أو ملابس بس. كلامك بيصير أقوى.", "المحل اللي فيه دفتر على الطاولة هو عميلك.",
        "روح وقت هدوء المحل، مو وقت الزحمة.", "المحلات الجديدة لسه ما تعودت على طريقة، كلّمهم أول.",
        "لو صاحب المحل مو موجود خذ وقت رجوعه، ولا تشرح للعامل.", "جرّب الورش وقطع الغيار، ديونهم كثيرة ومحد يزورهم.",
        "الموزّع وتاجر الجملة يعرف خمسين محل، كسبه يفتح لك باب.", "المطاعم والكافيهات يهمها الدخل والمصروف كل ليلة، كلّمهم من هذا الباب.",
        "المكتبات ومحلات الجوالات قطعها كثيرة، وريهم المخزون والباركود.", "خلّ التاجر يمسك الجوال ويجرّب بنفسه."),
    "follow": (
        "ارجع لواحد قال لك «بفكر» واسأله إيش اللي وقّفه.", "رسالة قصيرة لتاجر زرته: «جرّبت النظام؟ محتاج مساعدة؟»",
        "عميلك القديم اسأله عن رأيه، وبعدها اسأله مين يعرف.", "اكتب اسم كل واحد وعدك وموعده، الذاكرة تخون.",
        "اللي رفض من شهر يمكن تغيّر وضعه، سلام خفيف ما يضر.", "ساعد عميل مشترك في شي صغير اليوم، بيذكرك عند غيره.",
        "اتصل بآخر تاجر اشترك وتأكد إنه مرتاح.", "لو التاجر مشغول قل له: «أعطيني يوم يناسبك» واكتبه قدامه.",
        "المتابعة الثالثة هي اللي تقفل غالباً، لا توقف عند الأولى."),
    "talk": (
        "لا تبدأ بالسعر، ابدأ بسؤال عن أكثر شي يتعبه.", "اسمع أكثر مما تتكلم، التاجر بيقول لك إيش يشتي.",
        "احكِ له قصة تاجر ضاع عليه دين ونسيه.", "لو قال «غالي» اسأله كم يضيع عليه من ديون منسية في السنة.",
        "لو قال «ما أعرف للتقنية» خلّه يسجّل عملية وحدة قدامك.", "قل الحقيقة دايماً، اللي ما يعمله النظام قل ما يعمله.",
        "قل له إن النظام يشتغل بدون إنترنت، كثير ما يعرفون.", "ثلاث جمل تكفي: إيش هو، إيش يحل، وكيف نجرب.",
        "ابتسم وسلّم باسمه لو تعرفه، أول عشر ثواني تفرق.", "اختم دايماً بسؤال: «نبدأ اليوم أو بكرة؟»",
        "لو سأل سؤال ما تعرفه اسألني أنا وارجع له بالجواب.", "قل له كيف يعرف ربحه اليوم بضغطة، هذي تهم الكل."),
    "online": (
        "صوّر شاشة تقرير حلو من النظام وحطه في حالتك.", "اكتب منشور قصير: «عندك محل وديونك في دفتر؟ كلّمني».",
        "ادخل مجموعة تجار في منطقتك وساعد في سؤال قبل ما تعرض شي.", "سجّل مقطع نص دقيقة وأنت تسوي فاتورة من الجوال.",
        "رد على كل رسالة بسرعة، اللي يرد أول يكسب.", "خلّ كودك محفوظ في رسالة جاهزة تنسخها بلحظة.",
        "شارك مقطع من «سناب» أو «تيك توك» يشرح مشكلة الديون بطريقة تضحك."),
    "plan": (
        "حدّد رقم صغير لليوم: ثلاث محادثات. وبعدها ارتاح.", "اكتب قبل النوم أول اسم بتكلمه بكرة.",
        "رتّب مشاويرك على طريق واحد وتوفّر مواصلات.", "شوف «التقارير» دقيقة: أي أسبوع كان أحسن لك وإيش سويت فيه؟",
        "امسح من قائمتك اللي رفض ثلاث مرات، وقتك أغلى.", "اشحن جوالك ونزّل آخر تحديث قبل ما تطلع.",
        "جرّب معي: اسألني كيف أرد على تاجر متردد، وأنا أدرّبك.", "تعلّم زر واحد جديد في النظام كل يوم."),
    "team": (
        "لو عندك صاحب يدور شغل عرّفه على البرنامج من «الفريق».", "كلّم عضو من فريقك اليوم واسأله وين وقف.",
        "اطلع جولة مع عضو جديد، يتعلم منك وتتحمس معه.", "شارك فريقك أحسن جملة نجحت معك هالأسبوع."),
}

# ── the day itself ──  (occasion or weekday; replaces the idea)
DAY = {
    "friday": ("جمعة مباركة. اليوم للأهل، ولو جات سيرة الشغل في الغداء احكِ عن نظامك.", "جمعتك طيبة. ارتاح اليوم ورتّب أسماء السبت.",
               "جمعة خير عليك. سلّم على جيرانك بعد الصلاة، نصهم عندهم تجارة.", "يوم الجمعة أحسن وقت لرسالة لطيفة لعميل قديم."),
    "thursday": ("آخر الأسبوع زحمة في الأسواق، والتاجر يحس فيها بتعب الدفتر.", "الخميس الناس مجتمعة، اسأل عن أصحاب المحلات.", "قفّل أسبوعك بمتابعة اللي وعدوك."),
    "saturday": ("السبت بداية حلوة، التجار يرتبون أسبوعهم.", "أول أيام الأسبوع عند كثير من المحلات، كن أول زاير."),
    "month_end": ("آخر الشهر التاجر يحسب ديونه، وهذا أحسن وقت تكلمه عنها.", "الناس تقفل حسابات الشهر دحين. وريهم كيف تنقفل بضغطة."),
    "month_start": ("أول الشهر الرواتب نزلت والناس تبدأ ترتّب.", "شهر جديد: حط لك هدف عدد عمليات واكتبه."),
    "winter": ("الجو بارد، ابدأ متأخر شوي وركّز على وقت الظهر.", "موسم الشتاء، محلات الملابس والتدفئة شغالة، ابدأ بها."),
    "summer": ("الحر قوي الظهر، خلّ الجولة بدري أو بعد العصر.", "الصيف موسم الأعراس والسفر، محلاتها شغالة وتحتاج ترتيب."),
    "spring": ("الجو حلو للمشي، شارع كامل اليوم ما يتعبك.", "أيام الربيع الناس مرتاحة وتسمع."),
    "autumn": ("موسم المدارس والرجعة للشغل، المكتبات والملابس وقتها.", "الجو تعدّل، فرصة تزيد جولة في الأسبوع."),
    "ramadan_soon": ("قرّب رمضان، والمحلات تجهّز بضاعتها. وريهم المخزون قبل الزحمة.", "قبل رمضان ديون المحلات تكثر، كلّمهم عن تسجيلها من بدري."),
    "ramadan_start": ("مبارك عليك الشهر. خفّف الجولات وخلّها بعد العصر أو بعد التراويح.", "رمضان كريم. ابدأ الشهر بسلام على كل عملائك."),
    "ramadan": ("في رمضان التاجر يصحى متأخر، ليله أحسن من نهاره.", "بعد التراويح السوق حي، ساعة وحدة تكفي.", "دعوة فطور فيها ناس كثير، وكلمة طيبة تفتح باب.",
                "محلات المواد الغذائية في أعز موسمها، بس كلّمهم وقت الهدوء."),
    "last_ten": ("العشر الأواخر، تقبّل الله. الشغل يلحق، ورسالة تهنئة للعملاء تكفي.", "محلات الملابس والحلويات في زحمة العيد، خذ مواعيدهم لبعد العيد."),
    "after_eid": ("خلص العيد والتاجر يحسب كم باع. وقت مناسب تزوره.", "سلام العيد عذر حلو ترجع فيه لكل واحد وعدك."),
    "before_adha": ("أيام مباركة. هنّئ عملاءك بالعشر واسأل عنهم.", "قبل الأضحى السوق شغال، خذ مواعيد لبعد العيد."),
    "hijri_year": ("سنة هجرية جديدة، كل عام وأنت بخير. إيش هدفك فيها؟", "بداية سنة: مين أول تاجر فيها؟"),
    "ashura": ("أيام عاشوراء، تقبّل الله صيامك. خلّ شغلك اليوم خفيف.", "صيام مقبول. اتصال ومتابعة تكفي اليوم."),
}
EID = (("عيدكم مبارك يا {name}", "كل عام وأنت بخير وعساك من عوّاده. اليوم للفرح والأهل، والشغل ينتظر."),
       ("عيد سعيد يا {name}", "تقبّل الله منا ومنك. ولو سلّمت على تاجر تعرفه، سلامك يكفي."),
       ("من العايدين يا {name}", "انبسط مع أهلك. رسالة تهنئة لعملائك وأصحابك أحلى تسويق."))


def situations(f: dict) -> list[tuple[str, dict]]:
    """What is true of him now, the pressing things first."""
    lead, ops, team = f["leads"], f["operations"], f["team"]
    out: list[tuple[str, dict]] = []
    if lead["new"]:
        return [("leads_new", {"n": lead["new"]})]
    if lead["in_progress"]:
        out.append(("leads_running", {"n": lead["in_progress"]}))
    if f.get("can_request_payout"):
        out.append(("payout", {}))
    if not f.get("has_location"):
        out.append(("no_area", {}))
    days, since = f.get("days_since_approval"), ops["days_since_last"]
    if ops["last_7_days"] >= 3:
        out.append(("hot", {"n": ops["last_7_days"]}))
    if not ops["approved"] and not ops["pending_review"]:
        out.append(("first", {}))
    elif since is not None and since >= 4:
        out.append(("quiet", {"n": since}))
    if days is not None and days <= 21:
        out.append(("newbie", {}))
    elif days is not None and days >= 60 and ops["approved"]:
        out.append(("veteran", {"n": days}))
    if ops["pending_review"]:
        out.append(("pending", {"n": ops["pending_review"]}))
    if ops["rejected"] >= 2 and ops["rejected"] >= ops["approved"]:
        out.append(("rejected", {}))
    if ops["approved"] and not ops["approved_desktop"]:
        out.append(("desktop", {"rate": f["rates"]["desktop"]}))
        if ops["approved_mobile"] >= 3:
            out.append(("phone_seller", {}))
    if team.get("to_next") and team["size"]:
        out.append(("team", {"n": team["to_next"], "level": team["next_level"]}))
    elif not team["size"]:
        out.append(("team_small", {}))
    if f.get("best_time"):
        out.append((f["best_time"], {}))
    for a in f.get("areas") or []:
        out.append(("area", {"area": a}))
    if f.get("region") and not f.get("areas"):
        out.append(("region", {"area": f["region"]}))
    out.append(("steady", {}))
    return out


# «3 يوم» → «3 أيام», «1 عملية» → «عملية واحدة»: (one, two, three to ten, more).
_FORMS = {"طلب جديد": ("طلب جديد", "طلبين جديدة", "طلبات جديدة", "طلب جديد"), "طلب": ("طلب واحد", "طلبين", "طلبات", "طلب"),
          "عملية": ("عملية واحدة", "عمليتين", "عمليات", "عملية"), "عمليات": ("عملية واحدة", "عمليتين", "عمليات", "عملية"),
          "يوم": ("يوم واحد", "يومين", "أيام", "يوم"), "أيام": ("يوم واحد", "يومين", "أيام", "يوم"),
          "أعضاء": ("عضو واحد", "عضوين", "أعضاء", "عضو"), "مسوقين": ("مسوق واحد", "اثنين", "مسوقين", "مسوق")}


def count_words(text: str) -> str:
    def fix(m):
        n, one = int(m[1]), _FORMS[m[2]]
        return one[0] if n == 1 else one[1] if n == 2 else f"{n} {one[2] if 3 <= n <= 10 else one[3]}"
    return re.sub(r"(?<![\d.])(\d+) (طلب جديد|طلب|عمليات|عملية|يوم|أيام|أعضاء|مسوقين)(?!\w)", fix, text)


def day_key(day: date) -> Optional[str]:
    return hijri.occasion(day) or {4: "friday", 3: "thursday", 5: "saturday"}.get(day.weekday()) or (
        "month_end" if day.day >= 28 else "month_start" if day.day <= 2 else None)


def is_eid(day: date) -> bool:
    return hijri.occasion(day) == "eid"


def _mix(*parts) -> int:
    h = 5381
    for c in "|".join(str(p) for p in parts):
        h = (h * 33 ^ ord(c)) & 0x3FFFFFFF
    return h


def compose(f: dict, key: str, hour: int, day: date, seen: frozenset = frozenset()) -> tuple[str, str]:
    """(title, body) for one marketer. [key] tells marketers apart, [seen] holds
    the bodies he already got: the first new one from today's place on is sent."""
    name = (f.get("name") or "").split()
    name = name[0] if name else "بطل"
    turn = day.toordinal() + (0 if hour == 8 else 5003)
    title = TITLES[hour][(_mix(key, "t") + turn) % len(TITLES[hour])].format(name=name)
    if is_eid(day):
        t, b = EID[(_mix(key, "eid") + turn) % len(EID)]
        return t.format(name=name), b
    here = situations(f)
    special = day_key(day)
    if special == "friday" and here[0][0] != "leads_new":
        here = [("steady", {})]                                            # a day of rest: nothing to chase
    kinds = [k for k in IDEAS if k != "team" or f["team"]["size"]]
    if f.get("days_since_approval") is not None and f["days_since_approval"] <= 21:
        kinds = ["friends", "talk", "friends", "plan", "shops"]          # a beginner starts with those who know him
    body = ""
    for step in range(90):
        n = turn + step * 7 + _mix(key)
        what, params = here[n % len(here)]
        line = SITUATION[what][(n // len(here)) % len(SITUATION[what])].format(**params)
        line = count_words(line)
        kind = kinds[n % len(kinds)]
        if special and hour == 8 and step < len(DAY[special]):
            idea = DAY[special][(n + step) % len(DAY[special])]
        elif step == 0 and turn % 9 == 4:
            pool = DAY[hijri.season(day)]
            idea = pool[n % len(pool)]
        else:
            idea = IDEAS[kind][(n // len(kinds) + step) % len(IDEAS[kind])]
        body = f"{line} {idea}"
        if body not in seen:
            break
    return title, body


# ── written by the model, checked here ──

_ASK = """اكتبي إشعاراً واحداً قصيراً لمسوّق يبيع اشتراكات نظام FYONA المحاسبي للتجار والأفراد. أنتِ سارة، صديقته ومدربته.
اللهجة: عربية عامية بسيطة مفهومة، لا فصحى. نبرة ودودة وصادقة بلا مبالغة ولا وعود.
ابنيه على وضعه ويومه أدناه، وأعطيه فكرة واحدة جديدة يقدر يعملها اليوم (محلات، أو أهل وأصحاب ومعارف، أو متابعة عميل، أو نشر، أو فريقه). لا تكرري شيئاً من «آخر ما وصله».
ممنوع: أي رقم غير موجود في وضعه، أسعار أو خصومات، روابط، ذكر أنك برنامج أو نموذج.
أعيدي JSON فقط: {"title": "حتى ٥ كلمات", "body": "جملتان قصيرتان"}"""
_BANNED = re.compile(r"https?:|www\.|ذكاء|اصطناع|نموذج لغ|DeepSeek|ChatGPT|\bAI\b|ضمان|مضمون|%\s*خصم|خصم|سعر", re.I)
_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")


def brief(f: dict, hour: int, day: date) -> dict:
    """What the model is told: his situation without his name, code or number."""
    return {"الوقت": "الصباح" if hour == 8 else "بعد الظهر", "اليوم": hijri.describe(day), "مناسبة": day_key(day),
            "أيامه معنا": f.get("days_since_approval"), "عملياته": f["operations"],
            "طلبات التفعيل": {k: v for k, v in f["leads"].items() if k != "passed_to_others"},
            "نسبه": f["rates"], "فريقه": {k: f["team"][k] for k in ("size", "to_next", "next_level")},
            "المحافظة": f.get("region"), "مناطقه": f.get("areas"), "رصيده جاهز للصرف": bool(f.get("can_request_payout"))}


def checked(raw: str, facts_text: str, seen: frozenset) -> Optional[tuple[str, str]]:
    try:
        data = json.loads(raw)
        title, body = (" ".join(str(data.get(k) or "").split()) for k in ("title", "body"))
    except (ValueError, AttributeError):
        return None
    if not (4 <= len(title) <= 48 and 25 <= len(body) <= 240) or body in seen or _BANNED.search(title + " " + body):
        return None
    letters = re.findall(r"[^\W\d_]", body)
    if sum("\u0600" <= c <= "\u06ff" for c in letters) < len(letters) * .8:
        return None
    known = set(re.findall(r"\d+", facts_text.translate(_DIGITS)))
    if any(n not in known for n in re.findall(r"\d+", (title + body).translate(_DIGITS))):
        return None
    return title, body


async def written(f: dict, hour: int, day: date, seen: frozenset, last: list[str]) -> Optional[tuple[str, str]]:
    """The model's own message for him, or None (then the composed one goes)."""
    from app.core.config import settings
    from app.domain.services import sara_model
    if not (settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY):
        return None
    mine = json.dumps(brief(f, hour, day), ensure_ascii=False)
    try:
        res = await sara_model.client().chat.completions.create(
            messages=[{"role": "system", "content": _ASK},
                      {"role": "user", "content": f"وضعه:\n{mine}\n\nآخر ما وصله:\n" + "\n".join(last[:6])}],
            response_format={"type": "json_object"}, model=settings.SARA_MODEL, max_tokens=300, temperature=0.9,
            extra_body={"thinking": {"type": "disabled"}})
        return checked((res.choices[0].message.content or "").strip(), mine, seen)
    except Exception as exc:  # noqa: BLE001 - a reminder never waits for the model
        logger.warning("partner_rush_model_failed", error=str(exc)[:200])
        return None
