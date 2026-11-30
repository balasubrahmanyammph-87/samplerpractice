install.packages(c("glue","tidyverse","haven","assertthat","huxtable","data.table","hms","lubridate","pharmaRTF","admiral"))



library(glue)
library(tidyverse)
library(haven)
library(assertthat)
library(huxtable)
library(data.table)
library(hms)
library(lubridate)
library(pharmaRTF)
library(admiral)

# read input datasets -----------------------------------------------------
demog02 <- demog

ipadmin01 <- ipadmin
eos01 <- eos
enrl01 <- enrlment
rand0 <- rand

# studyid,usubjid,Race

demog3 <-demog02 |>admiral::convert_blanks_to_na() |> 
         mutate( 
                DOMAIN="DM",
                SITEID=substr(pt,1,2),
                STUDYID=study,
                USUBJID=paste(study,pt,sep="-"),
                SEX1 = case_when(
                                 sex == "Female" ~ "F",
                                 sex == "Male"   ~ "M",
                                 TRUE            ~ NA_character_
                                ),
                ETHINCITY=ethnic,
                AGE=ifelse(!is.na(age_raw),as.integer(age_raw),NA_integer_),
                AGEU=toupper(age_rawu),
                RACE0=race) |> 
                select(-c(sex,race)) |> 
                rename(SEX=SEX1) |> 
          mutate(
                RACEOTH=ifelse(!is.na(racesp),racesp,NA_character_)
                )


rficdtc0 <-enrl01 |>convert_blanks_to_na() |> 
     mutate( 
                DOMAIN="DM",
                SITEID=substr(pt,1,2),
                STUDYID=study,
                USUBJID=paste(study,pt,sep="-"),
                RFICDTC=ifelse(!is.na(icdt_raw),format_ISO8601(as_date(icdt_raw,format ="%d/%m/%Y" )),NA_character_ ),
                ENRLDTC=ifelse(!is.na(enrldt_raw),format_ISO8601(as_date(enrldt_raw,format ="%d/%m/%Y" )),NA_character_ ),
                RANDDTC=ifelse(!is.na(randdt_raw),format_ISO8601(as_date(randdt_raw,format ="%d/%m/%Y" )),NA_character_ )
                
           ) |> select(USUBJID,RFICDTC,RANDDTC,ENRLDTC)

#####=============================
##### RFXSTDTC, RFXENDTC,RFPENDTC
#####=============================

names(ipadmin)

rfxstdc <- ipadmin |> convert_blanks_to_na() |> filter(as.numeric(ipqty_raw) >0) |> 
                                                 mutate(USUBJID=paste(study,pt,sep="-"),
                                                        DTC=if_else(!is.na(ipstdt_raw),format_ISO8601(as_date(ipstdt_raw,format="%d/%m/%Y")),NA_character_),
                                                        TM = case_when(
                                                                      is.na(ipsttm_raw) ~ NA_character_,
                                                                      nchar(ipsttm_raw) == 4 ~ paste0("0", ipsttm_raw),
                                                                      nchar(ipsttm_raw) == 5 ~ ipsttm_raw,
                                                                      TRUE ~ NA_character_
                                                                      ),
                                                        RFXSTDTC= paste(DTC,"T",TM)
                                                        ) |> arrange(USUBJID,RFXSTDTC) |> 
                                                             group_by(USUBJID) |> slice_head(n=1) |> ungroup() |> select(USUBJID,RFXSTDTC,ipboxid)


rfxendtc <- ipadmin |> convert_blanks_to_na() |> filter(as.numeric(ipqty_raw) >0) |> 
  mutate(USUBJID=paste(study,pt,sep="-"),
         DTC=if_else(!is.na(ipstdt_raw),format_ISO8601(as_date(ipstdt_raw,format="%d/%m/%Y")),NA_character_),
         TM = case_when(
           is.na(ipsttm_raw) ~ NA_character_,
           nchar(ipsttm_raw) == 4 ~ paste0("0", ipsttm_raw),
           nchar(ipsttm_raw) == 5 ~ ipsttm_raw,
           TRUE ~ NA_character_
         ),
         RFXENDTC= paste(DTC,"T",TM)
  ) |> arrange(USUBJID,desc(RFXENDTC)) |> 
  group_by(USUBJID) |> slice_head(n=1) |> ungroup() |> select(USUBJID,RFXENDTC)




rfpendt <- eos |> convert_blanks_to_na() |> filter(eoscat=="End of Study") |> 
                  mutate(USUBJID=paste0(study,"-",pt),
            
                        RFENDTC=ifelse(!is.na(eostdt_raw),format_ISO8601(as_date(eostdt_raw,format="%d/%m/%Y")),NA_character_ ))|> select(USUBJID,RFENDTC)


        
dthdtc <- eos |> filter(eoscat=="End of Study" & eoterm=="Death") |> 
                  mutate(USUBJID=paste0(study,"-",pt),
                         DTHDTC=ifelse(!is.na(eostdt_raw),format_ISO8601(as_date(eostdt_raw,format="%d/%m/%Y")),NA_character_ ),
                         DTHFL=ifelse(!is.na(eostdt_raw),"Y",NA_character_)
                  ) |> select(USUBJID,DTHDTC,DTHFL)

                     
#### --armcd &  ---arm 

#Join enrlment.randno (nonmissing and nonempty) to rand.rand_id. Take rand.tx_cd. 
#If parsed enrldt_raw is missing, set SCRNFAIL; 
#else if parsed randdt_raw is missing, set NOTASSGN; otherwise retain tx_cd.


armcd0 <- dplyr::left_join(enrlment,rand,by=join_by(randno==rand_id)) |> 
          convert_blanks_to_na() |> 
           mutate( ARMCD=case_when(is.na(enrldt_raw)~"SCRNFAIL",
                                  is.na(randdt_raw)~"NOTASSGN",
                                  !is.na(tx_cd)~tx_cd,
                                  TRUE~NA_character_
                                  ),
                    ARM=case_when(is.na(enrldt_raw)~"Screen Failure",
                                is.na(randdt_raw)~"Not Assigned",
                                !is.na(tx_cd)&tx_cd=="ACTIVE"~"Active",
                                !is.na(tx_cd)&tx_cd=="PBO"~"Placebo",
                                TRUE~NA_character_
                                ),
                   USUBJID=paste0(study,"-",pt)
             
                  ) |> select(USUBJID,ARMCD,ARM)

### Look up the selected first exposure IPADMIN.ipboxid in box.kitid. 
#### Use ACTIVE or PBO from box.content; otherwise leave missing. 
#### In order, override to SCRNFAIL if parsed enrollment date is missing, NOTASSGN if parsed randomization date is missing, or
#### NOTTRT if RFXSTDTC is missing.
  
BOX0 <- box |> admiral::convert_blanks_to_na() |> dplyr::mutate(ACTARMCD=dplyr::case_when(!is.na(content) &content=="ACTIVE"~"ACTIVE",
                                                                                          !is.na(content) &content=="PBO"~"PBO"
                                                                                          )
                                                                )




                                                
                            