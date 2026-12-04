// InkCore.cpp - the cleaning engine, built on qpdf.
//
// Mirrors prototype/inksaver.py (the reference version of the rules): change and
// test the rules there first, then port the change here.
//
// Each page's content stream is parsed into (operands, operator) instructions and
// written back with these changes:
//   * images (XObject and inline) and shadings (sh) are dropped
//   * filled paths are dropped, unless thin (<= line_max pt on their short side) -
//     those are rules / table borders and are kept
//   * fill+stroke paths keep only their outline
//   * every color operator becomes black
//   * Form XObjects are cleaned the same way, recursively
//   * non-link annotations are removed
// Text-showing operators are copied unchanged, so text in any font type survives.

#include "InkCore.h"

#include <qpdf/QPDF.hh>
#include <qpdf/QPDFObjectHandle.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFPageObjectHelper.hh>
#include <qpdf/QPDFWriter.hh>

#include <algorithm>
#include <array>
#include <cstring>
#include <exception>
#include <set>
#include <string>
#include <vector>

namespace {

using Matrix = std::array<double, 6>;  // PDF matrix [a b c d e f]
const Matrix kIdentity = {1, 0, 0, 1, 0, 0};

Matrix multiply(const Matrix &a, const Matrix &b) {  // a x b
    return {a[0] * b[0] + a[1] * b[2], a[0] * b[1] + a[1] * b[3],
            a[2] * b[0] + a[3] * b[2], a[2] * b[1] + a[3] * b[3],
            a[4] * b[0] + a[5] * b[2] + b[4], a[4] * b[1] + a[5] * b[3] + b[5]};
}

struct Point { double x, y; };

Point apply(const Matrix &m, double x, double y) {
    return {m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]};
}

struct Instruction {
    std::vector<QPDFObjectHandle> operands;
    std::string op;          // "INLINE IMAGE" for a whole BI ... EI block
};

// Collects a content stream as instructions. Inline images (BI ... ID <data> EI)
// are folded into a single "INLINE IMAGE" instruction.
class Collector : public QPDFObjectHandle::ParserCallbacks {
  public:
    std::vector<Instruction> out;

    void handleObject(QPDFObjectHandle obj) override {
        if (in_inline_image_) {
            if (obj.isOperator() && obj.getOperatorValue() == "EI") {
                in_inline_image_ = false;
                out.push_back({{}, "INLINE IMAGE"});
            }
            return;
        }
        if (obj.isInlineImage()) {  // some qpdf versions deliver the image without BI/EI
            operands_.clear();
            out.push_back({{}, "INLINE IMAGE"});
            return;
        }
        if (obj.isOperator()) {
            std::string op = obj.getOperatorValue();
            if (op == "BI") {
                in_inline_image_ = true;
                operands_.clear();
                return;
            }
            out.push_back({std::move(operands_), op});
            operands_.clear();
        } else {
            operands_.push_back(obj);
        }
    }
    void handleEOF() override {}

  private:
    std::vector<QPDFObjectHandle> operands_;
    bool in_inline_image_ = false;
};

const std::set<std::string> kNonStrokeColor = {"rg", "k", "g", "sc", "scn", "cs"};
const std::set<std::string> kStrokeColor = {"RG", "K", "G", "SC", "SCN", "CS"};
const std::set<std::string> kPathBuild = {"m", "l", "c", "v", "y", "re", "h"};
const std::set<std::string> kFillOnly = {"f", "F", "f*"};
const std::set<std::string> kTextShow = {"Tj", "TJ", "'", "\""};

std::string fillStrokeToStroke(const std::string &op) {  // B, B* -> S ; b, b* -> s
    return (op == "B" || op == "B*") ? "S" : "s";
}

bool isFillStroke(const std::string &op) {
    return op == "B" || op == "B*" || op == "b" || op == "b*";
}

double num(QPDFObjectHandle h) { return h.isNumber() ? h.getNumericValue() : 0.0; }

QPDFObjectHandle lookupXObject(QPDFObjectHandle resources, QPDFObjectHandle name) {
    if (!name.isName() || !resources.isDictionary()) return QPDFObjectHandle::newNull();
    QPDFObjectHandle xobjects = resources.getKey("/XObject");
    if (!xobjects.isDictionary()) return QPDFObjectHandle::newNull();
    return xobjects.getKey(name.getName());
}

bool isSubtype(QPDFObjectHandle xobj, const char *subtype) {
    return xobj.isStream() && xobj.getDict().getKey("/Subtype").isNameAndEquals(subtype);
}

std::vector<Instruction> parse(QPDFObjectHandle pageOrForm) {
    Collector c;
    QPDFPageObjectHelper(pageOrForm).parseContents(&c);
    return std::move(c.out);
}

class Cleaner {
  public:
    Cleaner(QPDF &pdf, const ink_options &opt, ink_report &rep) : pdf_(pdf), opt_(opt), rep_(rep) {}

    void cleanPage(QPDFPageObjectHelper &page, int number) {
        QPDFObjectHandle resources = page.getAttribute("/Resources", false);
        std::vector<Instruction> instructions = parse(page.getObjectHandle());

        if (opt_.skip_pages_without_text && !hasText(instructions, resources, 0)) {
            if (rep_.skipped_count < INK_MAX_SKIPPED) rep_.skipped[rep_.skipped_count] = number;
            rep_.skipped_count++;
            return;
        }

        std::string data = clean(instructions, resources, kIdentity);
        page.getObjectHandle().replaceKey("/Contents", QPDFObjectHandle::newStream(&pdf_, data));
        removeAnnotations(page.getObjectHandle());
    }

  private:
    QPDF &pdf_;
    const ink_options &opt_;
    ink_report &rep_;
    std::set<QPDFObjGen> doneForms_;

    // Does this content (or a form it draws) show any text?
    bool hasText(const std::vector<Instruction> &instructions, QPDFObjectHandle resources, int depth) {
        for (const auto &ins : instructions) {
            if (kTextShow.count(ins.op)) return true;
            if (ins.op == "Do" && depth < 8 && !ins.operands.empty()) {
                QPDFObjectHandle xo = lookupXObject(resources, ins.operands[0]);
                if (isSubtype(xo, "/Form")) {
                    QPDFObjectHandle formRes = xo.getDict().getKey("/Resources");
                    if (!formRes.isDictionary()) formRes = resources;
                    if (hasText(parse(xo), formRes, depth + 1)) return true;
                }
            }
        }
        return false;
    }

    static void emit(std::string &out, const std::vector<QPDFObjectHandle> &operands, const std::string &op) {
        for (const auto &o : operands) {
            out += QPDFObjectHandle(o).unparse();
            out += ' ';
        }
        out += op;
        out += '\n';
    }

    std::string clean(const std::vector<Instruction> &instructions, QPDFObjectHandle resources, const Matrix &ctm0) {
        std::string out;
        std::vector<Matrix> stack;
        Matrix ctm = ctm0;
        std::vector<Point> pts;

        for (const auto &ins : instructions) {
            const std::string &o = ins.op;
            const auto &args = ins.operands;

            if (o == "q") {
                stack.push_back(ctm);
            } else if (o == "Q") {
                if (stack.empty()) { ctm = ctm0; } else { ctm = stack.back(); stack.pop_back(); }
            } else if (o == "cm" && args.size() == 6) {
                Matrix m = {num(args[0]), num(args[1]), num(args[2]), num(args[3]), num(args[4]), num(args[5])};
                ctm = multiply(m, ctm);
            }

            // --- path construction: remember page-space points for the size test
            if (kPathBuild.count(o)) {
                if (o == "re" && args.size() == 4) {
                    double x = num(args[0]), y = num(args[1]), w = num(args[2]), h = num(args[3]);
                    pts.push_back(apply(ctm, x, y));
                    pts.push_back(apply(ctm, x + w, y + h));
                    pts.push_back(apply(ctm, x + w, y));
                    pts.push_back(apply(ctm, x, y + h));
                } else {
                    for (size_t i = 0; i + 1 < args.size(); i += 2)
                        pts.push_back(apply(ctm, num(args[i]), num(args[i + 1])));
                }
                emit(out, args, o);
                continue;
            }

            if (kFillOnly.count(o)) {
                bool thin = false;
                if (!pts.empty()) {
                    double minX = pts[0].x, maxX = pts[0].x, minY = pts[0].y, maxY = pts[0].y;
                    for (const auto &p : pts) {
                        minX = std::min(minX, p.x); maxX = std::max(maxX, p.x);
                        minY = std::min(minY, p.y); maxY = std::max(maxY, p.y);
                    }
                    thin = std::min(maxX - minX, maxY - minY) <= opt_.line_max;
                }
                if (thin) {
                    rep_.lines_kept++;
                    emit(out, args, o);
                } else {
                    rep_.fills_removed++;
                    emit(out, {}, "n");  // end the path without painting (keeps any clip intact)
                }
                pts.clear();
                continue;
            }
            if (isFillStroke(o)) {
                rep_.fills_to_outline++;
                emit(out, {}, fillStrokeToStroke(o));
                pts.clear();
                continue;
            }
            if (o == "S" || o == "s" || o == "n") {
                emit(out, args, o);
                pts.clear();
                continue;
            }

            // --- colors: everything becomes black
            if (kNonStrokeColor.count(o)) { out += "0 g\n"; continue; }
            if (kStrokeColor.count(o)) { out += "0 G\n"; continue; }

            // --- images and shadings
            if (o == "sh") { rep_.shadings++; continue; }
            if (o == "INLINE IMAGE") { rep_.inline_images++; continue; }
            if (o == "Do" && !args.empty()) {
                QPDFObjectHandle xo = lookupXObject(resources, args[0]);
                if (isSubtype(xo, "/Image")) { rep_.images++; continue; }
                if (isSubtype(xo, "/Form")) cleanForm(xo, resources, ctm);
            }

            emit(out, args, o);
        }
        return out;
    }

    void cleanForm(QPDFObjectHandle form, QPDFObjectHandle parentResources, const Matrix &ctm) {
        QPDFObjGen id = form.getObjGen();
        if (doneForms_.count(id)) return;
        doneForms_.insert(id);
        rep_.forms++;

        QPDFObjectHandle dict = form.getDict();
        Matrix fm = kIdentity;
        QPDFObjectHandle m = dict.getKey("/Matrix");
        if (m.isArray() && m.getArrayNItems() == 6)
            for (int i = 0; i < 6; i++) fm[i] = num(m.getArrayItem(i));

        QPDFObjectHandle res = dict.getKey("/Resources");
        if (!res.isDictionary()) res = parentResources;

        std::string data = clean(parse(form), res, multiply(fm, ctm));
        form.replaceStreamData(data, QPDFObjectHandle::newNull(), QPDFObjectHandle::newNull());
    }

    void removeAnnotations(QPDFObjectHandle page) {
        QPDFObjectHandle annots = page.getKey("/Annots");
        if (!annots.isArray()) return;
        QPDFObjectHandle keep = QPDFObjectHandle::newArray();
        int n = annots.getArrayNItems();
        for (int i = 0; i < n; i++) {
            QPDFObjectHandle a = annots.getArrayItem(i);
            if (a.isDictionary() && a.getKey("/Subtype").isNameAndEquals("/Link")) {
                keep.appendItem(a);
            } else {
                rep_.annots_removed++;
            }
        }
        page.replaceKey("/Annots", keep);
    }
};

void setError(char *err, size_t len, const char *msg) {
    if (!err || len == 0) return;
    std::strncpy(err, msg, len - 1);
    err[len - 1] = '\0';
}

}  // namespace

extern "C" int ink_clean(const char *input, const char *output, ink_options options,
                         ink_report *report, char *err, size_t err_len) {
    ink_report local{};
    ink_report &rep = report ? *report : local;
    rep = ink_report{};
    try {
        QPDF pdf;
        pdf.setSuppressWarnings(true);
        pdf.processFile(input);

        QPDFPageDocumentHelper doc(pdf);
        std::vector<QPDFPageObjectHelper> pages = doc.getAllPages();
        rep.pages = static_cast<int>(pages.size());

        Cleaner cleaner(pdf, options, rep);
        int number = 1;
        for (auto &page : pages) cleaner.cleanPage(page, number++);

        doc.removeUnreferencedResources();  // drops the removed images from the file

        QPDFWriter writer(pdf, output);
        writer.write();
        return 1;
    } catch (std::exception &e) {
        setError(err, err_len, e.what());
        return 0;
    } catch (...) {
        setError(err, err_len, "unknown error");
        return 0;
    }
}
